import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/services/playback_source.dart';
import 'package:watchto/services/stream_resolver.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/services/hls_server_io.dart';

void main() {
  test('Windows buffer separates VOD startup, recovery and live limits', () {
    const vod = PlaybackBuffer(live: false, highRate: true);
    final start = vod.properties(1, starting: true);
    expect(start['cache-pause-wait'], '2.0');
    expect(start['cache-secs'], '45');
    expect(start['demuxer-readahead-secs'], '30');
    expect(start['demuxer-max-bytes'], '${192 << 20}');
    final fast = vod.properties(2, starting: false);
    expect(fast['cache-pause-wait'], '6.0');
    expect(fast['demuxer-readahead-secs'], '60');
    expect(fast['cache-secs'], '90');
    const live = PlaybackBuffer(live: true, highRate: true);
    expect(live.properties(2, starting: false)['cache-secs'], '8');
    expect(live.properties(1, starting: true)['cache-pause-wait'], '0.5');
  });

  test('Windows HLS recovery keeps 1440p60, paired audio and frees the master', () async {
    const master = '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",URI="https://example.org/audio.m3u8"\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=12000000,AUDIO="audio"\nhttps://example.org/video.m3u8\n';
    final source = await PlaybackSource.fromResolved({
      'streamUrl': 'https://example.org/video.m3u8',
      'hlsMaster': master,
      'quality': '1440p',
      'fps': 59.94,
    }, windowsEdl: true);
    addTearDown(source.release);
    expect(source.highFrameRate, isTrue);
    expect(source.isHls, isTrue);
    final uri = Uri.parse(source.url);
    expect(uri.host, '127.0.0.1');
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final response = await (await client.getUrl(uri)).close();
    expect(await utf8.decoder.bind(response).join(), master);
    source.release();
    expect((await (await client.getUrl(uri)).close()).statusCode, 404);
  });

  test('anonymous resolver denial is reported without prompting for sign-in', () async {
    const id = 'f-9IaGAlgEA';
    final calls = <int?>[];
    final resolver = StreamResolver(stream: (id, {maxHeight}) async {
      calls.add(maxHeight);
      throw StateError('LOGIN_REQUIRED');
    });
    final video = VideoItem.fromMap({'id': id});
    for (final quality in ['Auto', '1440p', '2160p']) {
      await expectLater(
        resolver.openWithFallback(video, quality, (choice, timeout) async {
          await resolver.resolve(video, quality: choice);
        }),
        throwsA(StreamFailure.anonymousUnavailable),
      );
    }
    await expectLater(resolver.parse('https://youtu.be/$id'), throwsA(StreamFailure.anonymousUnavailable));
    expect(calls, [null, 1440, 2160, null]);
    expect(await resolver.parse('not a link'), isNull);
  });

  group('high-resolution VOD index', () {
    final base = Uri.parse('https://media.example/video/main.m3u8');
    final audio = Uri.parse('https://media.example/audio.m3u8?token=A%2FB');
    const playlist = '''#EXTM3U
#EXT-X-MAP:URI="init.mp4"
#EXTINF:3.083,
part.m4s?sig=A%2FB,1;2
#EXTINF:6.917,
https://edge.example/next.m4s
#EXT-X-ENDLIST
''';

    const transportAudio = '#EXTM3U\n#EXTINF:10,\naudio.ts\n#EXT-X-ENDLIST\n';

    test('indexes fMP4 audio with its own durations and base URL', () {
      final index = LocalHlsServer.fragmentIndex(
        playlist,
        base,
        audio,
        audioText: playlist.replaceFirst('3.083', '3.096').replaceFirst('6.917', '6.904'),
      );
      final tracks = index.split('!new_stream\n');
      expect(tracks, hasLength(2));
      expect(tracks.first, contains('https://media.example/video/init.mp4'));
      expect(tracks.first, contains('length=3.083'));
      expect(tracks.last, startsWith('!mp4_dash,init='));
      expect(tracks.last, contains('https://media.example/init.mp4'));
      expect(tracks.last, contains('part.m4s?sig=A%2FB,1;2,length=3.096'));
      expect(tracks.last, endsWith('length=6.904\n'));
    });

    test('keeps initialization, signed URLs, durations and TS audio', () {
      String quote(String url) => '%${url.length}%$url';
      expect(
        LocalHlsServer.fragmentIndex(playlist, base, audio, audioText: transportAudio),
        [
          '# mpv EDL v0',
          '!mp4_dash,init=${quote('https://media.example/video/init.mp4')}',
          '${quote('https://media.example/video/part.m4s?sig=A%2FB,1;2')},length=3.083',
          '${quote('https://edge.example/next.m4s')},length=6.917',
          '!new_stream',
          quote(audio.toString()),
          '',
        ].join('\n'),
      );
    });

    test('rejects unsupported or incomplete timelines', () {
      for (final input in [
        playlist.replaceFirst('#EXT-X-ENDLIST', ''),
        playlist.replaceFirst('#EXT-X-MAP:URI="init.mp4"', ''),
        playlist.replaceFirst('3.083', 'NaN'),
        playlist.replaceFirst('3.083', '0'),
        playlist.replaceFirst('#EXTINF:', '#EXT-X-BYTERANGE:20\n#EXTINF:'),
        playlist.replaceFirst('https://edge.example/', 'file:///'),
      ]) {
        expect(
          () => LocalHlsServer.fragmentIndex(input, base, audio, audioText: transportAudio),
          throwsFormatException,
        );
      }
    });
  });

  test('manual 4K cannot silently open a lower muxed source', () async {
    const streamUrl = 'https://example.org/video.mp4';
    final resolver = StreamResolver(
      stream: (id, {maxHeight}) async {
        expect(maxHeight, 2160);
        return {
          'quality': '1080p',
          'streamUrl': streamUrl,
        };
      },
    );
    final video = VideoItem.fromMap({'id': '3AYEIes83I8'});
    await expectLater(
      resolver.resolve(video, quality: '2160p'),
      throwsA(StreamFailure.qualityUnavailable),
    );
    final source = await resolver.resolve(video, quality: '2160p', automaticRetry: true);
    addTearDown(source.release);
    expect(source.url, streamUrl);
  });

  test('native playback keeps the original HTTPS URL', () {
    const streamUrl = 'https://rr.example.googlevideo.com/videoplayback?id=1';
    final source = PlaybackSource.fromMap({'streamUrl': streamUrl});
    addTearDown(source.release);

    expect(source.url, 'watchto://rr.example.googlevideo.com/videoplayback?id=1');
    expect(source.nativeUrl, streamUrl);
  });

  test('timed out Auto retries once; manual quality stays fixed', () async {
    final resolver = StreamResolver();
    final video = VideoItem.fromMap({'id': '3AYEIes83I8'});
    final attempts = <String>[];
    Future<void> fail(String quality, Duration timeout) async {
      attempts.add(quality);
      throw TimeoutException('stalled', timeout);
    }

    for (final choice in ['Auto', '2160p']) {
      await expectLater(
        resolver.openWithFallback(video, choice, fail),
        throwsA(isA<TimeoutException>()),
      );
    }
    expect(attempts, ['Auto', '480p', '2160p']);
  });

  test(
    'Auto reuses preview once; retry and manual quality resolve fresh',
    () async {
      final calls = <int?>[];
      final resolver = StreamResolver(
        stream: (id, {maxHeight}) async {
          calls.add(maxHeight);
          return {
            'id': id,
            'streamUrl': 'https://example.org/${calls.length}.m3u8',
          };
        },
      );
      const link = 'https://youtu.be/3AYEIes83I8';
      final video = (await resolver.parse(link))!;
      expect(
        (await resolver.resolve(video, quality: 'Auto')).url,
        endsWith('1.m3u8'),
      );
      await resolver.resolve(video, quality: 'Auto');
      await resolver.parse(link);
      await resolver.resolve(video, quality: '480p');
      expect(calls, [null, null, null, 480]);
    },
  );

  test('large HLS jumps use keyframes outside forward buffer only', () {
    final hls = PlaybackSource.fromMap({
      'streamUrl': 'https://example.org/main.m3u8?rev=3',
    });
    final file = PlaybackSource.fromMap({
      'streamUrl': 'https://example.org/main.mp4',
    });
    const from = Duration(seconds: 30);
    const buffered = Duration(seconds: 55);
    expect(
      hls.keyframeJump(from, const Duration(seconds: 108), buffered),
      isTrue,
    );
    expect(
      hls.keyframeJump(from, const Duration(seconds: 55), buffered),
      isFalse,
    );
    expect(
      hls.keyframeJump(from, const Duration(seconds: 23), buffered),
      isFalse,
    );
    expect(
      hls.keyframeJump(from, const Duration(seconds: 22), buffered),
      isTrue,
    );
    expect(
      file.keyframeJump(from, const Duration(seconds: 108), buffered),
      isFalse,
    );
  });

  test('adaptive >1080p carries an indexed DASH manifest to the player', () {
    const video =
        'https://rr1---sn-abc.googlevideo.com/videoplayback?itag=299&mime=video%2Fmp4';
    const audio =
        'https://rr1---sn-abc.googlevideo.com/videoplayback?itag=251&mime=audio%2Fmp4';
    const mpd = '<?xml version="1.0"?><MPD><Period/></MPD>';
    final source = PlaybackSource.fromMap({
      'id': '3AYEIes83I8',
      'streamUrl': video,
      'audioUrl': audio,
      'dashUrl': mpd,
    });
    expect(source.isDash, isTrue);
    expect(source.isHls, isFalse);
    expect(source.dash, mpd);
    expect(source.dash, contains('MPD'));
  });

  test('1080p and below stays on the separate-track fast path', () {
    const video =
        'https://rr1---sn-abc.googlevideo.com/videoplayback?itag=137&mime=video%2Fmp4';
    const audio =
        'https://rr1---sn-abc.googlevideo.com/videoplayback?itag=140&mime=audio%2Fmp4';
    final source = PlaybackSource.fromMap({
      'id': '3AYEIes83I8',
      'streamUrl': video,
      'audioUrl': audio,
    });
    expect(source.isDash, isFalse);
    expect(source.url, video.replaceFirst('https:', 'watchto:'));
    expect(source.audioUrl, audio.replaceFirst('https:', 'watchto:'));
  });

  const video =
      'https://edge.googlevideo.com/videoplayback?itag=299&data=A%2FB';
  const audio = 'https://edge.googlevideo.com/videoplayback?itag=251';

  for (final quality in ['1440p', '2160p']) {
    test('Windows keeps hardware recovery available for ${quality}60', () async {
      for (final fps in [30, 59.94, 60]) {
        final source = await PlaybackSource.fromResolved({
          'quality': quality,
          'fps': fps,
          'streamUrl': video,
          'audioUrl': audio,
        }, windowsEdl: true);
        addTearDown(source.release);
        expect(source.highFrameRate, fps >= 59);
      }
    });
  }

  for (final quality in ['1080p', '1440p', '2160p']) {
    test('Windows $quality uses two private loopback EDL streams even with a cached MPD', () async {
      final source = await PlaybackSource.fromResolved({
        'quality': quality,
        'streamUrl': video,
        'audioUrl': audio,
        'dashUrl': '<MPD>$video</MPD>',
      }, windowsEdl: true);
      addTearDown(source.release);
      expect(source.isDash, isFalse);
      expect(source.isEdl, isTrue);
      expect(source.url, isNot(contains('googlevideo')));
      expect(source.url, isNot(contains('watchto://')));
      expect(source.nativeAudioUrl, audio);
      final tracks = source.url.substring(6).split(';!new_stream;');
      expect(tracks, hasLength(2));
      for (final track in tracks) {
        final local = track.substring(track.indexOf('http://'));
        expect(track, '!no_clip;!no_chapters;%${local.length}%$local');
        expect(Uri.parse(local).host, '127.0.0.1');
      }
      expect(tracks.first, endsWith('/video'));
      expect(tracks.last, endsWith('/audio'));
    });
  }

  test('diagnostics never print credentials or signed URLs', () {
    final summary = PlaybackSource.formatSummary({
      'videoItag': 313, 'codec': 'vp9', 'audioCodec': 'token=SECRET',
      'streamUrl': video, 'videoRanges': [0, 120, 121, 499], 'audioRanges': [audio],
    });
    expect(summary, 'Resolved videoItag=313 codec=vp9 videoRanges=[0, 120, 121, 499]');
    expect(PlaybackSource.mpvError('HTTP denied $video'), 'Media delivery failed');
    expect(PlaybackSource.mpvError('decoder error $audio'), 'Media decoder failed');
  });

  test(
    'split tracks retain exact query strings without storing URLs in rooms',
    () {
      final payload = {
        'id': 'xgSpG8UmStk',
        'streamUrl': video,
        'audioUrl': audio,
      };
      final source = PlaybackSource.fromMap(payload);
      expect(source.url, video.replaceFirst('https:', 'watchto:'));
      expect(source.audioUrl, audio.replaceFirst('https:', 'watchto:'));
      final item = VideoItem.fromMap(payload);
      expect(item.fromYouTube, isTrue);
      expect(item.streamUrl, isEmpty);
    },
  );

  test('ordinary combined media and manifests keep HTTPS and need no audio-add', () {
    for (final url in [
      'https://example.com/video.mp4',
      'https://manifest.googlevideo.com/api/manifest/hls_playlist/stream.m3u8',
      'https://example.com/video.mpd',
    ]) {
      final source = PlaybackSource.fromMap({'streamUrl': url});
      expect(source.url, url);
      expect(source.audioUrl, isNull);
    }
  });

  test('malformed primary and secondary media URLs fail before opening', () {
    for (final url in [
      '',
      'file:///bad',
      'watchto://bad',
      'https://',
      'https://example.com/file.mp4\nhttps://example.com/other.mp4',
      'https://name@edge.googlevideo.com/videoplayback',
      'https://edge.googlevideo.com:8000/videoplayback',
    ]) {
      expect(
        () => PlaybackSource.fromMap({'streamUrl': url}),
        throwsFormatException,
      );
      expect(
        () => PlaybackSource.fromMap({'streamUrl': video, 'audioUrl': url}),
        throwsFormatException,
      );
    }
  });

  test('delivery errors distinguish denial from a cache underrun', () {
    expect(PlaybackSource.deliveryError(0), isNull);
    expect(PlaybackSource.deliveryError(403), contains('denied'));
    expect(PlaybackSource.deliveryError(403), contains('403'));
    expect(PlaybackSource.deliveryError(503), contains('503'));
  });

  group('native room', () {
    late AppState state;
    late Room room;

    setUp(() {
      nativePlayback = true;
      state = AppState()..setDisplayName('Host');
      room = Room(
        id: 'room',
        code: 'ROOM',
        name: 'Room',
        hostId: 'you',
        video: VideoItem.fromMap({'id': 'xgSpG8UmStk', 'durationSec': 596}),
        playing: true,
        positionSec: 67,
      );
      state.openRoom(room);
    });

    tearDown(() {
      state.dispose();
      nativePlayback = false;
    });

    test('steady playback does not invalidate the entire app', () {
      void buffer(int seconds) => state.reportBuffer(
        room,
        revision: state.sourceRevision,
        buffered: Duration(seconds: seconds),
        buffering: false,
        percentage: 0,
      );
      buffer(80);
      var notifications = 0;
      state.addListener(() => notifications++);
      for (var second = 1; second <= 60; second++) {
        state.reportPlayback(room, position: 67 + second);
        buffer(80 + second);
      }
      expect(room.positionSec, 127);
      expect(state.bufferedUntilSec, 140);
      expect(notifications, 0);
      state.togglePlayback();
      expect(notifications, 1);
    });

    test('buffering preserves play intent and never undoes manual pause', () {
      void report(bool buffering) => state.reportBuffer(
        room,
        revision: state.sourceRevision,
        buffering: buffering,
        buffered: const Duration(seconds: 81),
        percentage: 42,
      );
      report(true);
      expect(state.buffering, isTrue);
      expect(state.bufferingProgress, 0.42);
      expect(state.bufferedUntilSec, 81);
      expect(room.playing, isTrue);
      state.togglePlayback();
      expect(state.buffering, isFalse);
      report(false);
      expect(room.playing, isFalse);
      expect(state.bufferingProgress, isNull);
    });

    test(
      'buffer updates are clamped, cleared on seek, and source-specific',
      () {
        final revision = state.sourceRevision;
        void report() => state.reportBuffer(
          room,
          revision: revision,
          buffering: false,
          buffered: const Duration(seconds: 900),
          percentage: 100,
        );
        report();
        expect(state.bufferedUntilSec, 596);
        state.seekTo(310);
        expect(state.bufferedUntilSec, 0);
        report();
        state.setQuality('720p');
        report();
        expect(state.bufferedUntilSec, 0);
        state.reportPlayback(room, error: 'Failed');
        expect(state.buffering, isFalse);
        state.leaveRoom();
        expect(state.bufferedUntilSec, 0);
      },
    );

    test(
      'denied media does not advance a queue even if demuxer reports end',
      () {
        state.enqueueVideo(VideoItem.fromMap({'id': 'jNQXAC9IVRw'}));
        state.completePlayback(
          room,
          position: const Duration(seconds: 596),
          deliveryError: PlaybackSource.deliveryError(403),
        );
        expect(state.playbackError, contains('403'));
        expect(room.queue, hasLength(1));
        expect(room.playing, isFalse);
        expect(room.positionSec, 67);
      },
    );

    test('quality reloads once without losing position or play intent', () {
      final initial = state.sourceRevision;
      state.setQuality('720p');
      state.setQuality('720p');
      expect(state.sourceRevision, initial + 1);
      expect(room.positionSec, 67);
      expect(room.playing, isTrue);
      state.togglePlayback();
      state.setQuality('360p');
      expect(room.positionSec, 67);
      expect(room.playing, isFalse);
    });

    test('unavailable options leave the current quality unchanged', () {
      state.setAvailableQualities(const ['Auto', '1080p', '720p']);
      final revision = state.sourceRevision;
      state.setQuality('2160p');
      expect(state.sourceRevision, revision);
      expect(room.quality, 'Auto');
      state.setQuality('720p');
      state.setQuality('2160p');
      expect(room.quality, '720p');
    });

    test('new video clears previous resolved qualities', () {
      state.setAvailableQualities(const ['Auto', '2160p', '1080p']);
      state.changeVideo(VideoItem.fromMap({'id': 'new-video'}));
      expect(room.availableQualities, isEmpty);
      expect(room.quality, 'Auto');
    });

    test('a shorter quality list does not silently change manual intent', () {
      state.setAvailableQualities(const ['Auto', '2160p']);
      state.setQuality('2160p');
      final source = PlaybackSource.fromMap({
        'streamUrl': 'https://media.example/movie.mp4',
        'qualities': ['Auto', '360p', '144p'],
      });
      state.setAvailableQualities(source.qualities);
      expect(room.quality, '2160p');
      expect(room.availableQualities, ['Auto', '360p', '144p']);
      state.setQuality('144p');
      expect(room.quality, '144p');
      state.setAvailableQualities(const ['Auto']);
      expect(room.quality, '144p');
      state.setQuality('Auto');
      expect(room.quality, 'Auto');
    });

    test('failed load stops playback; one tap retries with a fresh source', () {
      final initial = state.sourceRevision;
      state.reportPlayback(room, error: 'Stream unavailable');
      expect(room.playing, isFalse);
      state.togglePlayback();
      expect(state.playbackError, isNull);
      expect(state.sourceRevision, initial + 1);
      expect(room.playing, isTrue);
      expect(room.positionSec, 67);
    });

    test('queue advance replaces a failed source without leaving the room', () {
      final initial = state.sourceRevision;
      state.enqueueVideo(VideoItem.fromMap({'id': 'jNQXAC9IVRw'}));
      state.reportPlayback(room, error: 'Load failed');
      state.playNext();
      expect(state.activeRoom, same(room));
      expect(state.playbackError, isNull);
      expect(state.sourceRevision, initial + 1);
      expect(room.video.id, 'jNQXAC9IVRw');
      expect(room.positionSec, 0);
      expect(room.playing, isTrue);
    });

    test('early EOF preserves position and queue; real EOF plays next', () {
      state.enqueueVideo(VideoItem.fromMap({'id': 'jNQXAC9IVRw'}));
      state.completePlayback(room, position: const Duration(seconds: 56));
      expect(room.video.id, 'xgSpG8UmStk');
      expect(room.queue, hasLength(1));
      expect(room.playing, isFalse);
      expect(state.playbackError, isNotNull);
      state.togglePlayback();
      state.completePlayback(
        room,
        position: const Duration(milliseconds: 595990),
      );
      expect(room.video.id, 'jNQXAC9IVRw');
      expect(room.queue, isEmpty);
      expect(room.playing, isTrue);
    });

    test('completion and retry after leaving cannot affect a new room', () {
      state.leaveRoom();
      final other = Room(
        id: 'new',
        code: 'NEW',
        name: 'Other',
        hostId: 'you',
        video: room.video,
      );
      state.openRoom(other);
      state.enqueueVideo(VideoItem.fromMap({'id': 'jNQXAC9IVRw'}));
      state.completePlayback(room, position: const Duration(seconds: 596));
      state.reportPlayback(room, error: 'Stale response');
      expect(other.queue, hasLength(1));
      expect(state.playbackError, isNull);
    });
  });
}
