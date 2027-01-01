import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/services/desktop_player.dart';
import 'package:watchto/services/stream_resolver.dart';

class _Upstream implements HttpClient {
  _Upstream(this.port, this._client);
  final int port;
  final HttpClient _client;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri uri) {
    expect(uri.host, 'edge.googlevideo.com');
    return _client.openUrl(
      method,
      uri.replace(scheme: 'http', host: '127.0.0.1', port: port),
    );
  }

  @override
  void close({bool force = false}) => _client.close(force: force);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // Keep real loopback clients before the widget binding installs its HTTP
  // stub. The binding is needed here only for the native method channel.
  final localClient = HttpClient();
  final upstreamClient = HttpClient();
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Windows HLS player relays every upstream request with its extraction context', () async {
    final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final client = localClient;
    addTearDown(() async {
      client.close(force: true);
      await origin.close(force: true);
    });
    final requested = <String>[];
    origin.listen((request) async {
      requested.add(request.uri.path);
      expect(request.headers.value('origin'), 'https://www.youtube.com');
      expect(request.headers.value('referer'), 'https://www.youtube.com/');
      expect(request.headers.value('user-agent'), contains('Chrome/126.0.0.0'));
      if (request.uri.path == '/video.m3u8') {
        request.response.write('''#EXTM3U
#EXTINF:2,
part.m4s
#EXT-X-ENDLIST
''');
      } else {
        request.response.add([1, 2, 3]);
      }
      await request.response.close();
    });
    final upstream = _Upstream(origin.port, upstreamClient);
    late Map<String, dynamic> source;
    var detached = false;
    const channel = MethodChannel('watchto/player');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'gstOpen') {
        source =
            jsonDecode(call.arguments[0] as String) as Map<String, dynamic>;
        return 17;
      }
      if (call.method == 'detach') detached = true;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final player = GstPlayer(
      StreamResolver(
        stream: (_, {maxHeight}) async => {
          'streamUrl': 'https://edge.googlevideo.com/video.m3u8',
          'hlsMaster': '''#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=300000
https://edge.googlevideo.com/video.m3u8
''',
          'source': 'windows-hls',
        },
      ),
      'auto',
    );
    addTearDown(player.close);
    await HttpOverrides.runZoned(
      () => player.open(
        const VideoItem(
          id: 'abcdefghijk',
          title: 'Fixture',
          channel: 'Test',
          durationSec: 2,
          posterSeed: 'fixture',
          fromYouTube: true,
        ),
        'Auto',
        (playing: true, rate: 1.0, baseRate: 1.0, volume: 0.5, revision: 1),
        null,
      ),
      createHttpClient: (_) => upstream,
    );
    Future<String> document(String url) async => (await (await client.getUrl(
      Uri.parse(url),
    )).close()).transform(utf8.decoder).join();
    String mediaUri(String text) => const LineSplitter()
        .convert(text)
        .firstWhere((line) => line.startsWith('http'));
    final master = await document(source['uri'] as String);
    expect(master, isNot(contains('googlevideo.com')));
    final playlist = await document(mediaUri(master));
    final fragment = mediaUri(playlist);
    expect(await document(fragment), String.fromCharCodes([1, 2, 3]));
    expect(requested, ['/video.m3u8', '/part.m4s']);
    await player.close();
    expect(detached, isTrue);
    expect(
      (await (await client.getUrl(Uri.parse(fragment))).close()).statusCode,
      404,
    );
  });
}
