import 'dart:async';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:watchto/services/playback_source.dart';
import 'package:watchto/services/windows_player.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('watchto/player');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late WindowsPlayer owner;
  late Player player;
  late List<List<String>> commands;
  late List<String> events;
  late Map<String, dynamic> snapshot;
  late Completer<void> closed;
  late bool retry;

  setUp(() {
    commands = [];
    events = [];
    retry = false;
    closed = Completer<void>();
    snapshot = {
      'width': 3840,
      'height': 2160,
      'sampleRate': 48000,
      'buffer': 30,
      'fps': 59.94,
      'dropped': 3,
    };
    final port = ReceivePort();
    port.listen((message) {
      if (message == null) {
        events.add('destroy');
        port.close();
        closed.complete();
        return;
      }
      final (reply, args) = message as (SendPort, List<String>);
      if (args.isNotEmpty) commands.add(args);
      reply.send(args.isEmpty ? snapshot : <String, dynamic>{'ok': true});
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      events.add(call.method);
      if (retry && call.method == 'detach') {
        retry = false;
        throw PlatformException(code: 'temporary');
      }
      return null;
    });
    owner = WindowsPlayer.forTesting(port.sendPort, 9);
    player = Player(platformPlayer: owner);
    addTearDown(() async {
      await owner.dispose();
      await closed.future.timeout(const Duration(seconds: 2));
      messenger.setMockMethodCallHandler(channel, null);
    });
  });

  test(
    'direct source opens twice at the same resolution and resets on stop',
    () async {
      expect(player.platform, same(owner));
      final source = PlaybackSource.fromMap({
        'streamUrl': 'https://example.org/video',
      });
      for (var attempt = 0; attempt < 2; attempt++) {
        await source.open(
          player,
          current: () => true,
          timeout: const Duration(seconds: 2),
        );
        expect(player.state.width, 3840);
        expect(player.state.audioParams.sampleRate, 48000);
        expect(player.state.buffer.inSeconds, 30);
        expect(owner.sourceFps, 59.94);
        expect(owner.droppedFrames, 3);
      }
      await player.stop();
      expect(owner.dimensions.value.width, 0);
      expect(owner.sourceFps, 0);
      expect(owner.droppedFrames, 0);
      expect(player.state.audioParams.sampleRate, isNull);
      expect(events.where((event) => event == 'resize'), hasLength(2));
    },
  );

  test(
    'only VOD resumes; seek, loop, subtitles and audio reach one owner',
    () async {
      const start = Duration(milliseconds: 1250);
      await owner.load('vod', start, hls: true, live: false);
      expect(commands.last.last, contains('start=1.25'));
      await owner.load('live', start, hls: true, live: true);
      expect(commands.last.last, 'pause=yes');
      await player.play();
      await player.pause();
      await player.seek(start);
      await player.setPlaylistMode(PlaylistMode.single);
      await player.setAudioTrack(AudioTrack.uri('audio'));
      await player.setSubtitleTrack(SubtitleTrack.uri('captions'));
      expect(commands.skip(2), [
        ['set', 'pause', 'no'],
        ['set', 'pause', 'yes'],
        ['seek', '1.25', 'absolute+exact'],
        ['set', 'loop-file', 'inf'],
        ['audio-add', 'audio', 'select'],
        ['sub-add', 'captions', 'select'],
      ]);
    },
  );

  test('error can be retried and completed VOD can replay', () async {
    snapshot = {'error': true};
    final error = player.stream.error.first;
    await owner.load('bad', null, hls: false, live: false);
    expect(await error, isNotEmpty);
    snapshot = {'completed': true};
    final ended = player.stream.completed.firstWhere((value) => value);
    await owner.load('good', null, hls: false, live: false);
    await ended;
    snapshot = {};
    await player.play();
    expect(commands.last, ['set', 'pause', 'no']);
    expect(commands[2][1], 'good');
    expect(player.state.completed, isFalse);
  });

  test('detach retries before destroying the worker exactly once', () async {
    retry = true;
    await player.dispose();
    await owner.dispose();
    await closed.future.timeout(const Duration(seconds: 2));
    expect(events, ['detach', 'detach', 'destroy']);
  });
}
