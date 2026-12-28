import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:watchto/services/playback_source.dart';
import 'package:watchto/services/windows_playback.dart';
import 'package:watchto/services/windows_player.dart';

class _RelayTestBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  _RelayTestBinding();
  final path = Platform.environment['WATCHTO_TEST_PLANNER'];
  late final jobs = PlaybackJobs(DynamicLibrary.open(path!));
  final publicId = Platform.environment['WATCHTO_TEST_PUBLIC_VIDEO'];
  final useController =
      Platform.isWindows ||
      Platform.environment.containsKey('WATCHTO_TEST_MPV');
  const base = 'https://example.googlevideo.com';
  Matcher fails(String message) => throwsA(
    isA<StateError>().having((error) => error.message, 'reason', message),
  );

  Future<Player> bundledPlayer() async {
    const channel = MethodChannel('watchto/player');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'attach' ? 1 : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final owner = await WindowsPlayer.create(path!);
    if (owner == null) fail('Bundled Windows controller could not start');
    final player = Player(platformPlayer: owner);
    addTearDown(() => PlaybackSource.dispose(player));
    await owner.configure({
      'vo': 'null',
      'ao': 'null',
      if (!Platform.isWindows) 'hwdec': 'no',
    });
    return player;
  }

  test(
    'packaged Rust controller plays 2160p60 and separate audio through the Windows adapter',
    () async {
      final player = await bundledPlayer();
      final owner = player.platform as WindowsPlayer;
      await owner.load(
        File('test/fixtures/blank-2160p.webm').absolute.path,
        null,
        hls: false,
        live: false,
      );
      if (player.state.height != 2160) {
        await player.stream.height
            .firstWhere((height) => height == 2160)
            .timeout(const Duration(seconds: 15));
      }
      expect(owner.sourceFps, closeTo(60, 0.1));
      await player.setAudioTrack(
        AudioTrack.uri(File('test/fixtures/silence.m4a').absolute.path),
      );
      if (player.state.audioParams.sampleRate != 48000) {
        await player.stream.audioParams
            .firstWhere((audio) => audio.sampleRate == 48000)
            .timeout(const Duration(seconds: 10));
      }
      await player.play();
      await player.stream.position
          .firstWhere((time) => time.inMilliseconds >= 250)
          .timeout(const Duration(seconds: 10));
    },
    skip: path == null || !useController,
    timeout: const Timeout(Duration(seconds: 50)),
  );

  test(
    'opt-in signed-out acquisition and playback through the Rust relay',
    () async {
      final provider = WindowsPlayback(jobs);
      final method = switch (Platform.environment['WATCHTO_TEST_DELIVERY']) {
        'hls' => 'resolveHls',
        'tracks' => 'resolveTracks',
        _ => 'resolve',
      };
      final clock = Stopwatch()..start();
      final height = int.tryParse(
        Platform.environment['WATCHTO_TEST_HEIGHT'] ?? '',
      );
      final reply = await provider.invoke(method, {
        'id': publicId!,
        'maxHeight': height ?? 0,
      }) as Map<String, dynamic>;
      final acquired = clock.elapsedMilliseconds;
      expect(reply['id'] == publicId, isTrue);
      expect(reply['source'], anyOf('rust-tracks', 'rust-hls'));
      if (method == 'resolveHls') expect(reply['source'], 'rust-hls');
      if (method == 'resolveTracks') expect(reply['source'], 'rust-tracks');
      expect(reply['qualities'], contains('Auto'));
      expect(reply['streamUrl'] is String, isTrue);
      if (height != null) {
        expect(
          Platform.isWindows,
          isTrue,
          reason: 'Strict playback requires bundled libmpv',
        );
        expect(reply['isLive'], isFalse);
        expect(reply['durationSec'], greaterThan(60));
        expect(reply['quality'], '${height}p');
        expect(reply['fps'], closeTo(60, 0.1));
      }
      late WindowsRelay relay;
      final source = await PlaybackSource.fromResolved(
        reply,
        windowsEdl: true,
        prepareRelay: (args) async =>
            relay = await WindowsRelay.prepare(jobs, args),
      );
      addTearDown(source.release);
      expect(
        relay.urls.every((url) => Uri.parse(url).host == '127.0.0.1'),
        isTrue,
      );
      if (useController) {
        final player = await bundledPlayer();
        await source.open(
          player,
          current: () => true,
          live: reply['isLive'] == true,
        );
        await player.play();
        await player.stream.position
            .firstWhere((time) => time.inMilliseconds >= 500)
            .timeout(const Duration(seconds: 10));
        expect(player.state.height, greaterThan(0));
        expect(player.state.audioParams.sampleRate, greaterThan(0));
        if (height != null) {
          final owner = player.platform as WindowsPlayer;
          expect(player.state.height, height);
          expect(owner.sourceFps, closeTo(60, 0.1));
          var peakAhead = Duration.zero;
          await player.stream.position
              .firstWhere((position) {
                final ahead = player.state.buffer - position;
                if (ahead > peakAhead) peakAhead = ahead;
                return position.inSeconds >= 15;
              })
              .timeout(const Duration(seconds: 25));
          debugPrint(
            'Peak reserve ${peakAhead.inMilliseconds}ms; dropped frames ${owner.droppedFrames}',
          );
          expect(peakAhead.inSeconds, greaterThanOrEqualTo(30));
        }
      } else {
        final probe = await Process.run('ffmpeg', [
          '-nostdin',
          '-v',
          'error',
          '-xerror',
          for (final url in relay.urls) ...[
            '-rw_timeout',
            '12000000',
            '-i',
            url,
          ],
          '-map',
          '0:v:0',
          '-map',
          '${relay.urls.length - 1}:a:0',
          '-t',
          '1',
          '-f',
          'null',
          '-',
        ]);
        expect(
          probe.exitCode,
          0,
          reason: source.deliveryFailure ?? 'A/V decode failed',
        );
      }
      expect(source.deliveryFailure, isNull);
      debugPrint(
        '${reply['source']} ${reply['quality']} ${reply['fps']} fps: acquisition ${acquired}ms, A/V probe ${clock.elapsedMilliseconds - acquired}ms',
      );
    },
    timeout: const Timeout(Duration(seconds: 100)),
    skip: path == null || publicId == null,
  );

  test(
    'cursor stays with its provider and superseded results are discarded',
    () async {
      final waiting = Completer<Map<String, dynamic>>();
      final provider = WindowsPlayback.forTest((method, args, current) async {
        if (args['query'] == 'old') return waiting.future;
        if (args.containsKey('cursor')) expect(args['cursor'], 'abc');
        return {'items': [], 'next': 'abc'};
      });
      final old = expectLater(
        provider.invoke('search', {'query': 'old'}),
        fails('CANCELLED'),
      );
      final page = await provider.invoke('search', {'query': 'next'});
      waiting.complete({'items': []});
      await old;
      expect(page['next'], 'rust:abc');
      await provider.invoke('search', {'query': 'next', 'cursor': 'rust:abc'});
      await expectLater(
        provider.invoke('search', {'cursor': 'java:abc'}),
        fails('INVALID_CURSOR'),
      );
    },
  );

  test('missing Windows runtime never starts another provider', () async {
    for (final method in ['resolve', 'search', 'trending']) {
      await expectLater(
        WindowsPlayback(null).invoke(method, {}),
        fails('RUNTIME'),
      );
    }
  });

  test('invalidation also cancels an in-flight lookup', () async {
    final waiting = Completer<Map<String, dynamic>>();
    final provider = WindowsPlayback.forTest((method, args, current) async {
      if (method == 'resolve') return waiting.future;
      expect(method, 'invalidate');
      return {};
    });
    const args = {'id': 'abcdefghijk'};
    final old = expectLater(
      provider.invoke('resolve', args),
      fails('CANCELLED'),
    );
    await provider.invoke('invalidate', args);
    waiting.complete({});
    await old;
  });

  test('retry waits for Rust to evict the old inventory', () async {
    final cleared = Completer<Map<String, dynamic>>();
    final calls = <String>[];
    final provider = WindowsPlayback.forTest((method, args, current) async {
      calls.add(method);
      if (method == 'invalidate') return cleared.future;
      return {'id': args['id']};
    });
    const args = {'id': 'abcdefghijk'};
    final eviction = provider.invoke('invalidate', args);
    final retry = provider.invoke('resolveHls', args);
    expect(calls, ['invalidate']);
    cleared.complete({});
    await eviction;
    expect(await retry, args);
    expect(calls, ['invalidate', 'resolveHls']);
  });

  test(
    'DLL requests fail closed and cancelled jobs release capacity',
    () async {
      final provider = WindowsPlayback(jobs);
      await provider.invoke('invalidate', {'id': 'abcdefghijk'});
      await expectLater(
        provider.invoke('resolve', {'id': 'bad'}),
        fails('INVALID_REQUEST'),
      );
      await expectLater(
        provider.invoke('search', {'cursor': 'java:abc'}),
        fails('INVALID_CURSOR'),
      );
      for (var index = 0; index < 20; index++) {
        await expectLater(
          jobs.request('invalid', {}, () => false),
          fails('CANCELLED'),
        );
      }
      await expectLater(
        WindowsRelay.prepare(jobs, {
          'video': 'https://localhost/videoplayback',
        }),
        fails('INVALID_REQUEST'),
      );
    },
    skip: path == null,
  );

  test(
    'adaptive EDL and muxed sources use one native relay per source',
    () async {
      for (final split in [true, false]) {
        final source = await PlaybackSource.fromResolved(
          {
            'source': 'rust-tracks',
            'streamUrl': '$base/videoplayback?video',
            if (split) 'audioUrl': '$base/videoplayback?audio',
            'quality': '2160p',
            'fps': 60,
            'bitrate': 64000000,
          },
          windowsEdl: true,
          prepareRelay: (args) {
            expect(args['highRate'], isTrue);
            expect(args['bitrate'], 64000000);
            return WindowsRelay.prepare(jobs, args);
          },
        );
        addTearDown(source.release);
        expect(source.isEdl, split);
        expect(source.highFrameRate, isTrue);
        expect(source.bitrate, 64000000);
        expect(source.url, contains('127.0.0.1'));
        expect(source.url, isNot(contains('googlevideo')));
        final client = HttpClient();
        addTearDown(() => client.close(force: true));
        final request = await client.getUrl(
          Uri.parse(source.audioUrl ?? source.url),
        );
        request.headers.set('Range', 'bytes=9-2');
        final response = await request.close();
        expect(response.statusCode, 416);
        await response.drain<void>();
        expect(source.deliveryFailure, isNull);
        source.release();
      }
    },
    skip: path == null,
  );

  test(
    'live master pairs audio without exposing origins and closes with source',
    () async {
      final source = await PlaybackSource.fromResolved(
        {
          'source': 'rust-hls',
          'streamUrl': '$base/v.m3u8',
          'hlsAudio': '$base/a.m3u8',
          'isLive': true,
        },
        windowsEdl: true,
        prepareRelay: (args) => WindowsRelay.prepare(jobs, args),
      );
      addTearDown(source.release);
      expect(source.localMaster, isTrue);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final uri = Uri.parse(source.url);
      final response = await (await client.getUrl(uri)).close();
      final text = await utf8.decoder.bind(response).join();
      expect(text, contains('1.m3u8'));
      expect(text, contains('0.m3u8'));
      expect(text, isNot(contains('googlevideo')));
      source.release();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final fresh = HttpClient();
      addTearDown(() => fresh.close(force: true));
      await expectLater(fresh.getUrl(uri), throwsA(isA<SocketException>()));
    },
    skip: path == null,
  );
}
