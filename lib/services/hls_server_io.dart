import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// Serves assembled HLS masters over loopback HTTP.
///
/// A local `.m3u8` file makes ffmpeg restrict the protocol whitelist to
/// `file,crypto,data`, so the manifest's `https` media URLs are refused. Serving
/// the same text over `http://127.0.0.1` makes ffmpeg allow `https` again and
/// keeps every segment fetch direct (no proxying of media bytes needed).
class LocalHlsServer {
  static HttpServer? _server;
  static Future<void>? _starting;
  static final _random = Random.secure();
  static final Map<String, String> _documents = {};

  static Future<void> ensureStarted() =>
      _starting ??= _start().whenComplete(() => _starting = null);

  static Future<void> _start() async {
    if (_server != null) return;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen((request) async {
      final body = _documents[request.uri.path];
      if (request.method != 'GET' || body == null) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      request.response.headers.contentType = ContentType(
        'application',
        'vnd.apple.mpegurl',
      );
      request.response.headers.set('Cache-Control', 'no-store');
      request.response.write(body);
      await request.response.close();
    });
  }

  static String register(String text) {
    final server = _server;
    if (server == null) throw StateError('HLS server not started');
    final token = List.generate(
      4,
      (_) => _random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0'),
    ).join();
    final path = '/hls/$token.m3u8';
    _documents[path] = text;
    return 'http://127.0.0.1:${server.port}$path';
  }

  static Future<String> registerHighResolution(
    String variant,
    String audioUrl,
  ) async {
    final uriBase = _mediaUri(variant);
    final audio = _mediaUri(audioUrl);
    final client = HttpClient();
    try {
      final playlists = await Future.wait([
        _fetchPlaylist(client, uriBase),
        _fetchPlaylist(client, audio),
      ], eagerError: true).timeout(const Duration(seconds: 15));
      return register(
        fragmentIndex(playlists[0], uriBase, audio, audioText: playlists[1]),
      );
    } finally {
      client.close(force: true);
    }
  }

  static Uri _mediaUri(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        url.contains(RegExp(r'[\x00-\x20\x7f]'))) {
      throw const FormatException('Invalid high-resolution HLS URL');
    }
    return uri;
  }

  static Future<String> _fetchPlaylist(HttpClient client, Uri uri) async {
    final request = await client.getUrl(uri);
    request.headers.set(
      HttpHeaders.userAgentHeader,
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
    );
    request.headers.set(HttpHeaders.refererHeader, 'https://www.youtube.com/');
    request.headers.set('Origin', 'https://www.youtube.com');
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'High-resolution HLS playlist returned HTTP ${response.statusCode}',
      );
    }
    var bytes = 0;
    return response
        .map((chunk) {
          bytes += chunk.length;
          if (bytes > 4 * 1024 * 1024)
            throw const FormatException('Playlist too large');
          return chunk;
        })
        .transform(utf8.decoder)
        .join();
  }

  static String fragmentIndex(
    String text,
    Uri uriBase,
    Uri audio, {
    required String audioText,
  }) {
    final edl = StringBuffer('# mpv EDL v0\n');
    _appendTrack(edl, text, uriBase);
    edl.writeln('!new_stream');
    if (audioText.contains('#EXT-X-MAP:')) {
      _appendTrack(edl, audioText, audio);
    } else {
      edl.writeln(_quote(audio.toString()));
    }
    return edl.toString();
  }

  static String _quote(String value) => '%${utf8.encode(value).length}%$value';

  static void _appendTrack(StringBuffer edl, String text, Uri uriBase) {
    String fragment(String path) {
      final url = uriBase.resolve(path).toString();
      _mediaUri(url);
      return _quote(url);
    }

    double? segmentDuration;
    var hasInit = false;
    var hasEnd = false;
    var segments = 0;
    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.trim();
      if (line.startsWith('#EXT-X-KEY:') ||
          line.startsWith('#EXT-X-BYTERANGE:') ||
          line == '#EXT-X-DISCONTINUITY') {
        throw const FormatException('Unsupported high-resolution VOD layout');
      }
      if (line.startsWith('#EXT-X-MAP:')) {
        final match = RegExp(r'URI="([^"]+)"').firstMatch(line);
        if (match == null || hasInit || line.contains('BYTERANGE=')) {
          throw const FormatException(
            'Unsupported HLS initialization fragment',
          );
        }
        edl.writeln('!mp4_dash,init=${fragment(match.group(1)!)}');
        hasInit = true;
      } else if (line.startsWith('#EXTINF:')) {
        if (segmentDuration != null || hasEnd) {
          throw const FormatException('Unexpected HLS segment duration');
        }
        segmentDuration = double.tryParse(line.substring(8).split(',').first);
        if (segmentDuration == null ||
            !segmentDuration.isFinite ||
            segmentDuration <= 0) {
          throw const FormatException('Invalid HLS segment duration');
        }
      } else if (line == '#EXT-X-ENDLIST') {
        hasEnd = true;
      } else if (line.isNotEmpty && !line.startsWith('#')) {
        if (segmentDuration == null || !hasInit || hasEnd) {
          throw const FormatException('Invalid high-resolution HLS segment');
        }
        edl.writeln('${fragment(line)},length=$segmentDuration');
        segmentDuration = null;
        segments++;
      }
    }
    if (segments == 0 || segmentDuration != null || !hasEnd) {
      throw const FormatException('Incomplete high-resolution VOD playlist');
    }
  }

  static void release(String url) => _documents.remove(Uri.parse(url).path);
}
