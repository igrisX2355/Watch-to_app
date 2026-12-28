import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/services/playback_source.dart';
import 'package:watchto/services/windows_playback.dart';

void main() {
  final path = Platform.environment['WATCHTO_TEST_PLANNER'];
  late final jobs = PlaybackJobs(DynamicLibrary.open(path!));
  const base = 'https://example.googlevideo.com';
  Matcher fails(String message) => throwsA(
    isA<StateError>().having((error) => error.message, 'reason', message),
  );

  test(
    'cursor stays with its provider and superseded results are discarded',
    () async {
      final waiting = Completer<dynamic>();
      final provider = WindowsPlayback(null, (method, args) async {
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
      expect(page['next'], 'java:abc');
      await provider.invoke('search', {'query': 'next', 'cursor': 'java:abc'});
      await expectLater(
        provider.invoke('search', {'cursor': 'rust:abc'}),
        fails('INVALID_CURSOR'),
      );
    },
  );

  test(
    'DLL requests fail closed and cancelled jobs release capacity',
    () async {
      final provider = WindowsPlayback(
        jobs,
        (_, _) async => fail('unexpected Java fallback'),
      );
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
          },
          windowsEdl: true,
          prepareRelay: (args) => WindowsRelay.prepare(jobs, args),
        );
        addTearDown(source.release);
        expect(source.isEdl, split);
        expect(source.highFrameRate, isTrue);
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
