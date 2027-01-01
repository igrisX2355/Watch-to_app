import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/services/framework_client.dart';
import 'package:watchto/services/party_media.dart';

class ScreenApi extends FrameworkClient {
  ScreenApi() : super(baseUrl: 'https://screen.example');
  int grants = 0;
  final sharing = <Map<String, dynamic>>[];
  Future<Map<String, dynamic>> Function(int)? grant;

  @override
  Future<Map<String, dynamic>> screen(String room) async {
    final count = ++grants;
    return grant == null
        ? {'transport': 'moq', 'publisher': true, 'ticket': 'test', 'expires_in': 30}
        : await grant!(count);
  }

  @override
  Future<void> setSharing(String room, Map<String, dynamic> state) async {
    sharing.add(state);
  }
}

void main() {
  late ScreenApi api;
  late PartyMedia media;
  late List<String> commands;
  bool rejected = false;

  void setup() {
    api = ScreenApi();
    commands = [];
    rejected = false;
    media = PartyMedia(api, () {}, androidCapture: false,
        nativeCommand: (action, fields) {
      commands.add(action);
      return switch (action) {
        'status' => {'screen': true},
        'renewScreen' => {'renewed': true},
        _ => {'ok': !rejected},
      };
    });
    media.attach('room');
    addTearDown(() {
      media.detach();
      api.dispose();
    });
  }

  testWidgets('a transient grant failure keeps capture alive and renews automatically', (tester) async {
    setup();
    api.grant = (count) async {
      if (count == 2) throw const ApiException(503, 'temporary outage');
      return {'transport': 'moq', 'publisher': true, 'ticket': 'test', 'expires_in': 30};
    };
    await media.video(true);
    await tester.pump(const Duration(seconds: 12));
    expect(media.publishing, isTrue);
    expect(commands.where((action) => action == 'stopScreen'), isEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(api.grants, greaterThanOrEqualTo(3));
    expect(commands, contains('renewScreen'));
  });

  testWidgets('renewal refreshes the host sharing lease without changing pause state', (tester) async {
    setup();
    await media.video(true);
    await media.sharing(true);
    await tester.pump(const Duration(seconds: 12));
    expect(api.sharing.last['status'], 'paused');
    expect(api.sharing.where((state) => state['status'] == 'paused'), hasLength(2));
  });

  testWidgets('authorization loss stops capture and cancels all renewal retries', (tester) async {
    setup();
    api.grant = (count) async {
      if (count > 1) throw const ApiException(403, 'host changed');
      return {'transport': 'moq', 'publisher': true, 'ticket': 'test'};
    };
    await media.video(true);
    await tester.pump(const Duration(seconds: 12));
    expect(media.publishing, isFalse);
    final count = api.grants;
    await tester.pump(const Duration(seconds: 30));
    expect(api.grants, count);
  });

  testWidgets('a late grant after leaving cannot renew another room session', (tester) async {
    setup();
    final pending = Completer<Map<String, dynamic>>();
    api.grant = (count) async => count == 1
        ? {'transport': 'moq', 'publisher': true, 'ticket': 'first'}
        : await pending.future;
    await media.video(true);
    await tester.pump(const Duration(seconds: 12));
    media.detach();
    media.attach('other');
    pending.complete({'transport': 'moq', 'publisher': true, 'ticket': 'stale'});
    await tester.pump();
    expect(commands.where((action) => action == 'renewScreen'), isEmpty);
  });

  testWidgets('native screen rejection fails before announcing a live share', (tester) async {
    setup();
    rejected = true;
    await media.video(true);
    expect(media.publishing, isFalse);
    expect(media.error, isNotNull);
    expect(api.sharing.where((state) => state['status'] == 'live'), isEmpty);
  });
}
