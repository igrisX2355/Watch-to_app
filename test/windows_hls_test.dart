import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/services/hls_server_io.dart';
import 'package:watchto/services/playback_source.dart';

class _FixtureClient implements HttpClient {
  _FixtureClient(this.port);

  final int port;
  final _client = HttpClient();

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    expect(url.host, 'edge.googlevideo.com');
    return _client.openUrl(
      method,
      url.replace(scheme: 'http', host: '127.0.0.1', port: port),
    );
  }

  @override
  void close({bool force = false}) => _client.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'VOD relay rejects unexpected playlist and redirect destinations',
    () async {
      await LocalHlsServer.ensureStarted();
      final base = Uri.parse('https://edge.googlevideo.com/video.m3u8');
      for (final bad in [
        'file:///tmp/test',
        'http://127.0.0.1/a',
        'https://edge.googlevideo.com.invalid/a',
      ]) {
        expect(
          () => LocalHlsServer.register('#EXTM3U\n$bad\n', vod: base),
          throwsFormatException,
        );
      }
      final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => origin.close(force: true));
      var calls = 0;
      origin.listen((request) async {
        calls++;
        if (calls == 1) {
          request.response.statusCode = 302;
          request.response.headers.set('location', 'http://127.0.0.1/other');
        } else {
          request.response.write('#EXTM3U\n#EXTINF:3,\n0\n');
        }
        await request.response.close();
      });
      final fixture = _FixtureClient(origin.port);
      final url = HttpOverrides.runZoned(
        () => LocalHlsServer.register('#EXTM3U\n$base\n', vod: base),
        createHttpClient: (_) => fixture,
      );
      addTearDown(() => LocalHlsServer.release(url));
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final master = await (await client.getUrl(Uri.parse(url))).close();
      final video = Uri.parse(
        (await utf8.decoder.bind(master).join()).trim().split('\n').last,
      );
      for (var attempt = 1; attempt <= 2; attempt++) {
        final response = await (await client.getUrl(video)).close();
        expect(response.statusCode, 502);
        await response.drain<void>();
        expect(calls, attempt);
      }
    },
  );

  final folder = Platform.environment['WATCHTO_HLS_FIXTURE'];
  test(
    'FFmpeg decodes all 120 frames of numbered 2160p60 HLS with audio',
    () async {
      final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => origin.close(force: true));
      origin.listen((request) async {
        final name = request.uri.pathSegments.single;
        expect(name, isIn(['numbered.m3u8', 'init.mp4', '0', '1']));
        final bytes = await File('$folder/$name').readAsBytes();
        request.response.contentLength = bytes.length;
        request.response.add(bytes);
        await request.response.close();
      });
      final fixture = _FixtureClient(origin.port);
      const video = 'https://edge.googlevideo.com/numbered.m3u8';
      final source = await HttpOverrides.runZoned(
        () => PlaybackSource.fromResolved({
          'streamUrl': video,
          'hlsMaster':
              '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=16000000\n$video\n',
          'source': 'windows-hls',
          'quality': '2160p',
          'fps': 60,
        }, windowsEdl: true),
        createHttpClient: (_) => fixture,
      );
      addTearDown(source.release);
      final probe = await Process.run('ffprobe', [
        '-v',
        'error',
        '-count_frames',
        '-show_entries',
        'stream=codec_name,width,height,r_frame_rate,nb_read_frames',
        '-of',
        'csv',
        source.url,
      ]);
      expect(probe.exitCode, 0, reason: probe.stderr as String);
      expect(probe.stdout, contains('h264,3840,2160,60/1,120'));
      expect(probe.stdout, contains('aac'));
    },
    skip: folder == null,
  );

  test(
    'Windows HLS relays numbered audio and video, ranges and init',
    () async {
      final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => origin.close(force: true));
      const base = 'https://edge.googlevideo.com';
      const video = '$base/v/video.m3u8';
      const audio = '$base/a/audio.m3u8';
      const master =
          '#EXTM3U\n'
          '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="main",URI="$audio"\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=12000000,AUDIO="main"\n$video\n';
      final requests = <String>[];
      origin.listen((request) async {
        final response = request.response;
        requests.add(request.uri.toString());
        switch (request.uri.path) {
          case '/v/video.m3u8':
            response.write(
              '#EXTM3U\n#EXT-X-MAP:URI="init"\n'
              '#EXTINF:3.083,\n0?sig=A%2FB\n#EXT-X-ENDLIST\n',
            );
          case '/a/audio.m3u8':
            response.write('#EXTM3U\n#EXTINF:3.096,\n1\n#EXT-X-ENDLIST\n');
          case '/v/0':
            expect(request.headers.value('range'), 'bytes=2-4');
            response.statusCode = 206;
            response.headers.set('Content-Range', 'bytes 2-4/6');
            response.add([2, 3, 4]);
          default:
            response.add([1]);
        }
        await response.close();
      });

      final fixture = _FixtureClient(origin.port);
      final source = await HttpOverrides.runZoned(
        () => PlaybackSource.fromResolved({
          'streamUrl': video,
          'hlsMaster': master,
          'hlsAudio': audio,
          'source': 'windows-hls',
          'quality': '1080p',
          'fps': 60,
        }, windowsEdl: true),
        createHttpClient: (_) => fixture,
      );
      addTearDown(source.release);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      Future<HttpClientResponse> get(String url, {String? range}) async {
        final uri = Uri.parse(url);
        expect(uri.host, '127.0.0.1');
        final request = await client.getUrl(uri);
        if (range != null) request.headers.set('Range', range);
        return request.close();
      }

      Future<String> playlist(String url) async {
        final text = await utf8.decoder.bind(await get(url)).join();
        expect(text, isNot(contains('googlevideo')));
        return text;
      }

      String tagged(String text) =>
          RegExp('URI="([^"]+)"').firstMatch(text)![1]!;
      String media(String text) => const LineSplitter()
          .convert(text)
          .firstWhere((line) => line.startsWith('http'));

      final root = await playlist(source.url);
      final picture = await playlist(media(root));
      final sound = await playlist(tagged(root));
      expect(picture, contains('#EXTINF:3.083,'));
      expect(sound, contains('#EXTINF:3.096,'));
      expect(tagged(picture), endsWith('.mp4'));
      expect(media(picture), endsWith('.m4s'));
      expect(media(sound), endsWith('.ts'));
      await (await get(tagged(picture))).drain<void>();
      await (await get(media(sound))).drain<void>();
      final part = await get(media(picture), range: 'bytes=2-4');
      expect(part.statusCode, 206);
      expect(part.headers.value('content-range'), 'bytes 2-4/6');
      expect(await part.expand((chunk) => chunk).toList(), [2, 3, 4]);
      expect(requests, containsAll(['/v/init', '/a/1', '/v/0?sig=A%2FB']));
      source.release();
      expect((await get(media(sound))).statusCode, 404);
    },
  );
}
