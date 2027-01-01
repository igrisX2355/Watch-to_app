import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/services/framework_client.dart';
import 'package:watchto/services/party_media.dart';

class VoiceApi extends FrameworkClient {
  VoiceApi() : super(baseUrl: 'https://voice.example') {
    userId = 'local';
  }

  int grants = 0;
  bool muted = true;
  final updates = <(bool, bool)>[];
  Future<Map<String, dynamic>> Function(int)? grant;
  Future<void> Function(bool, bool)? update;

  @override
  Future<Map<String, dynamic>> relay(String room) async {
    final number = ++grants;
    return grant != null
        ? await grant!(number)
        : {'transport': 'moq', 'publisher': !muted, 'ticket': 'test'};
  }

  @override
  Future<void> voice(String room, bool muted, bool speaking) async {
    updates.add((muted, speaking));
    await update?.call(muted, speaking);
    this.muted = muted;
  }
}

void main() {
  late VoiceApi api;
  late PartyMedia media;
  late List<(String, Map<String, dynamic>)> commands;
  late List<MethodCall> native;
  Future<Object?> Function(MethodCall)? handler;
  bool rejectCommand = false;

  void setup({bool android = true}) {
    api = VoiceApi();
    commands = [];
    native = [];
    handler = null;
    rejectCommand = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(PartyMedia.channel, (call) async {
      native.add(call);
      if (call.method == 'voiceStatus' && handler == null) {
        return {'capture': true, 'output': true};
      }
      return handler == null ? true : await handler!(call);
    });
    media = PartyMedia(api, () {}, androidCapture: android,
        nativeCommand: (action, fields) {
      commands.add((action, fields));
      return switch (action) {
        'status' => {
            'connected': true,
            'rtt': 12,
            'levels': {'local': .1, 'peer': .1},
          },
        'renewVoice' => {'renewed': true},
        _ => {'ok': !rejectCommand},
      };
    });
    media.attach('room');
    addTearDown(() {
      media.detach();
      api.dispose();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(PartyMedia.channel, null);
    });
  }

  testWidgets('mic waits for listener join before requesting publish grant', (tester) async {
    setup();
    final listener = Completer<Map<String, dynamic>>();
    api.grant = (number) async => number == 1
        ? await listener.future
        : {'transport': 'moq', 'publisher': !api.muted, 'ticket': 'test'};
    final joining = media.joinVoice();
    final talking = media.toggleMic();
    await tester.pump();
    expect(api.updates.where((entry) => !entry.$1), isEmpty);
    listener.complete({'transport': 'moq', 'publisher': false, 'ticket': 'test'});
    await tester.pump();
    await joining;
    await talking;
    expect(media.mic, isTrue);
    expect(api.muted, isFalse);
    expect(commands.where((entry) => entry.$1 == 'voice')
        .map((entry) => entry.$2['publisher']), [false, true]);
  });

  testWidgets('late permission cannot reopen microphone after leaving', (tester) async {
    setup();
    await media.joinVoice();
    final permission = Completer<Object?>();
    handler = (call) async => call.method == 'mic' && call.arguments == true
        ? await permission.future : true;
    final talking = media.toggleMic();
    await tester.pump();
    media.stopVoice();
    permission.complete(true);
    await tester.pump();
    await talking;
    expect(media.mic, isFalse);
    expect(api.updates.where((entry) => !entry.$1), isEmpty);
    expect(native.last.method, 'mic');
    expect(native.last.arguments, false);
  });

  testWidgets('cancel during server unmute leaves server muted', (tester) async {
    setup();
    await media.joinVoice();
    final unmute = Completer<void>();
    api.update = (muted, speaking) async {
      if (!muted) await unmute.future;
    };
    final talking = media.toggleMic();
    await tester.pump();
    media.mute();
    unmute.complete();
    await tester.pump();
    await talking;
    expect(media.mic, isFalse);
    expect(api.muted, isTrue);
  });

  testWidgets('transient speaking telemetry failure does not mute audio', (tester) async {
    setup();
    await media.toggleMic();
    api.update = (muted, speaking) async {
      if (speaking) throw const ApiException(503, 'busy');
    };
    await tester.pump(const Duration(milliseconds: 220));
    expect(media.mic, isTrue);
    expect(media.connected, isTrue);
  });

  testWidgets('publisher denial never enables native microphone controls', (tester) async {
    setup();
    api.grant = (_) async => {'transport': 'moq', 'publisher': false, 'ticket': 'test'};
    await media.toggleMic();
    expect(media.mic, isFalse);
    expect(commands.where((entry) => entry.$1 == 'controls')
        .any((entry) => entry.$2['mic'] == true), isFalse);
  });

  testWidgets('native command rejection ends voice join immediately', (tester) async {
    setup();
    rejectCommand = true;
    await media.joinVoice();
    expect(media.error, isNotNull);
    expect(media.mic, isFalse);
    expect(commands.any((entry) => entry.$1 == 'stopVoice'), isTrue);
  });

  testWidgets('permission denial never unmutes the server', (tester) async {
    setup();
    handler = (call) async => call.method != 'mic';
    await media.toggleMic();
    expect(media.mic, isFalse);
    expect(api.updates.where((entry) => !entry.$1), isEmpty);
    expect(media.error, isNotNull);
  });

  testWidgets('simultaneous joins share one grant and wait for completion', (tester) async {
    setup();
    final grant = Completer<Map<String, dynamic>>();
    api.grant = (_) => grant.future;
    final first = media.joinVoice();
    final second = media.joinVoice();
    expect(identical(first, second), isTrue);
    expect(api.grants, 1);
    grant.complete({'transport': 'moq', 'publisher': false, 'ticket': 'test'});
    await first;
    await second;
    expect(commands.where((entry) => entry.$1 == 'voice'), hasLength(1));
  });

  testWidgets('speaker-only join never opens microphone permission', (tester) async {
    setup();
    await media.toggleSpeaker();
    expect(media.mic, isFalse);
    expect(native.any((call) => call.method == 'mic' && call.arguments == true), isFalse);
    expect(api.updates.where((entry) => !entry.$1), isEmpty);
  });

  testWidgets('Windows voice controls use the same grant upgrade without Android calls', (tester) async {
    setup(android: false);
    await media.toggleMic();
    expect(media.mic, isTrue);
    await media.toggleSpeaker();
    final controls = commands.lastWhere((entry) => entry.$1 == 'controls').$2;
    expect(controls['mic'], isTrue);
    expect(controls['speaker'], isFalse);
    expect(native, isEmpty);
  });

  testWidgets('authorization failure in speaking telemetry mutes microphone', (tester) async {
    setup();
    await media.toggleMic();
    api.update = (muted, speaking) async {
      if (speaking) throw const ApiException(403, 'muted by host');
    };
    await tester.pump(const Duration(milliseconds: 220));
    expect(media.mic, isFalse);
  });

  testWidgets('off-on during permission shares the pending native request', (tester) async {
    setup();
    await media.joinVoice();
    final permission = Completer<Object?>();
    handler = (call) async => call.method == 'mic' && call.arguments == true
        ? await permission.future : true;
    final first = media.toggleMic();
    await tester.pump();
    await media.toggleMic();
    final latest = media.toggleMic();
    await tester.pump();
    expect(native.where((call) => call.method == 'mic' && call.arguments == true), hasLength(1));
    permission.complete(true);
    await tester.pump();
    await Future.wait([first, latest]);
    expect(media.mic, isTrue);
    expect(api.muted, isFalse);
  });

  testWidgets('late grant from stopped join cannot replace a newer voice session', (tester) async {
    setup();
    final stale = Completer<Map<String, dynamic>>();
    api.grant = (number) async => number == 1 ? await stale.future
        : {'transport': 'moq', 'publisher': false, 'ticket': 'new'};
    final first = media.joinVoice();
    media.stopVoice();
    await media.joinVoice();
    stale.complete({'transport': 'moq', 'publisher': false, 'ticket': 'old'});
    await first;
    expect(commands.where((entry) => entry.$1 == 'voice').map((entry) => entry.$2['ticket']), ['new']);
  });

  testWidgets('native capture loss mutes without stopping the listener or video', (tester) async {
    setup();
    await media.toggleMic();
    media.publishing = true;
    handler = (call) async => call.method == 'voiceStatus'
        ? {'capture': false, 'output': true} : true;
    await tester.pump(const Duration(milliseconds: 220));
    expect(media.mic, isFalse);
    expect(api.muted, isTrue);
    expect(media.connected, isTrue);
    expect(media.publishing, isTrue);
    expect(media.error, contains('Microphone stopped'));
    expect(commands.where((command) => command.$1 == 'stopScreen'), isEmpty);
    media.publishing = false;
  });

  testWidgets('native output loss ends voice instead of claiming connected audio', (tester) async {
    setup();
    await media.toggleMic();
    handler = (call) async => call.method == 'voiceStatus'
        ? {'capture': true, 'output': false} : true;
    await tester.pump(const Duration(milliseconds: 220));
    expect(media.connected, isFalse);
    expect(media.mic, isFalse);
    expect(media.error, contains('Voice output stopped'));
    expect(native.any((call) => call.method == 'stopVoice'), isTrue);
  });

  testWidgets('stale native health cannot stop a rejoined voice session', (tester) async {
    setup();
    await media.joinVoice();
    final health = Completer<Object?>();
    handler = (call) async => call.method == 'voiceStatus' ? health.future : true;
    await tester.pump(const Duration(milliseconds: 220));
    expect(native.where((call) => call.method == 'voiceStatus'), hasLength(1));
    media.stopVoice();
    await media.joinVoice();
    handler = null;
    health.complete({'capture': false, 'output': false});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(media.connected, isTrue);
    expect(media.error, isNull);
  });

  testWidgets('native health requests never overlap', (tester) async {
    setup();
    await media.joinVoice();
    final health = Completer<Object?>();
    handler = (call) async => call.method == 'voiceStatus' ? health.future : true;
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump(const Duration(seconds: 1));
    expect(native.where((call) => call.method == 'voiceStatus'), hasLength(1));
    health.complete({'capture': false, 'output': true});
    await tester.pump();
    expect(media.mic, isFalse);
    expect(media.connected, isTrue);
  });

  testWidgets('voice health channel failure fails closed without touching playback', (tester) async {
    setup();
    await media.toggleMic();
    handler = (call) async {
      if (call.method == 'voiceStatus') throw PlatformException(code: 'device');
      return true;
    };
    await tester.pump(const Duration(milliseconds: 220));
    expect(media.mic, isFalse);
    expect(media.connected, isFalse);
    expect(media.error, contains('Voice device unavailable'));
    expect(commands.where((command) => command.$1 == 'stopScreen'), isEmpty);
  });

  testWidgets('stale capture health cannot mute a fresh microphone request', (tester) async {
    setup();
    await media.toggleMic();
    final health = Completer<Object?>();
    handler = (call) async => call.method == 'voiceStatus' ? health.future : true;
    await tester.pump(const Duration(milliseconds: 220));
    media.mute();
    await media.toggleMic();
    health.complete({'capture': false, 'output': true});
    await tester.pump();
    expect(media.mic, isTrue);
    expect(api.muted, isFalse);
  });

  testWidgets('native health timeout closes voice and releases microphone', (tester) async {
    setup();
    await media.toggleMic();
    final health = Completer<Object?>();
    handler = (call) async => call.method == 'voiceStatus' ? health.future : true;
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump(const Duration(seconds: 2));
    expect(media.connected, isFalse);
    expect(media.mic, isFalse);
    expect(media.error, contains('Voice device unavailable'));
    health.complete({'capture': true, 'output': true});
    await tester.pump();
    expect(media.mic, isFalse);
  });

  testWidgets('speaking and native health polling preserve existing video ducking', (tester) async {
    setup();
    await media.toggleMic();
    await tester.pump(const Duration(milliseconds: 220));
    expect(media.duckVideo, isTrue);
    expect(commands.where((command) => ['stopScreen', 'pause', 'screen'].contains(command.$1)), isEmpty);
  });
  testWidgets('service recovery retains voice while headset endpoints reopen', (tester) async {
    setup();
    await media.toggleMic();
    handler = (call) async => call.method == 'voiceStatus'
        ? {'capture': false, 'output': false, 'recovering': true} : true;
    await tester.pump(const Duration(milliseconds: 220));
    expect(media.connected, isTrue);
    expect(media.mic, isTrue);
    expect(media.status, contains('Reconnecting'));
    expect(native.where((call) => call.method == 'stopVoice'), isEmpty);
    handler = null;
    await tester.pump(const Duration(milliseconds: 220));
    expect(media.connected, isTrue);
    expect(media.mic, isTrue);
    expect(media.error, isNull);
    media.stopVoice();
    expect(media.mic, isFalse);
  });

}
