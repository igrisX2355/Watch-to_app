import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'opening_planner.dart';
import 'diagnostics.dart';

class LocalHlsServer {
  static HttpServer? _server;
  static Future<void>? _starting;
  static final _random = Random.secure();
  static final Map<String, String> _documents = {};
  static final Map<String, _VodRelay> _relays = {};

  static Future<void> ensureStarted() =>
      _starting ??= _start().whenComplete(() => _starting = null);

  static Future<void> _start() async {
    if (_server != null) return;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen(_serve);
  }

  static Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    final path = request.uri.path;
    try {
      response.headers.set('Cache-Control', 'no-store');
      final body = _documents[path];
      final relay = _relays[path.substring(0, path.lastIndexOf('/') + 1)];
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
      } else if (body != null) {
        _playlist(response, body);
      } else if (relay != null) {
        await relay.serve(request);
      } else {
        response.statusCode = HttpStatus.notFound;
      }
    } catch (_) {
      WindowsDiagnostics.record('hls.serve', {'category': 'RELAY_FAILED'});
      try {
        response.statusCode = HttpStatus.badGateway;
      } on StateError {
        return;
      }
    } finally {
      response.close().ignore();
    }
  }

  static void _playlist(HttpResponse response, String text) {
    final bytes = utf8.encode(text);
    response.headers.contentType = ContentType(
      'application',
      'vnd.apple.mpegurl',
    );
    response.contentLength = bytes.length;
    response.add(bytes);
  }

  static String register(String text, {Uri? vod}) {
    final server = _server;
    if (server == null) throw StateError('HLS server not started');
    final token = List.generate(
      4,
      (_) => _random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0'),
    ).join();
    final folder = '/hls/$token/';
    final path = '${folder}master.m3u8';
    final base = 'http://127.0.0.1:${server.port}';
    if (vod != null) {
      final relay = _VodRelay('$base$folder');
      try {
        text = relay.rewrite(text, vod, master: true);
        _relays[folder] = relay;
      } catch (_) {
        relay.close();
        rethrow;
      }
    }
    _documents[path] = text;
    return '$base$path';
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
          if (bytes > 4 * 1024 * 1024) {
            throw const FormatException('Playlist too large');
          }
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

  static void prefetch(String url, Duration start, {OpeningPlanner? planner}) {
    if (planner == null && !Platform.isWindows) return;
    _relays[Uri.parse(url).resolve('.').path]?.prefetch(start, planner ?? NativeOpening.plan);
  }

  static void release(String url) {
    final uri = Uri.parse(url);
    _documents.remove(uri.path);
    _relays.remove(uri.resolve('.').path)?.close();
  }
}

class _VodRelay {
  _VodRelay(this.base);

  final String base;
  final _client = HttpClient();
  final _resources = <String, Uri>{};
  final _playlists = <String, Future<String>>{};
  final _opening = <String, Future<_Fragment?>>{};
  static const _limit = 32 << 20;
  int _reserved = 0;
  Timer? _expiry;
  bool _closed = false;
  static const _timeout = Duration(seconds: 10);
  static final _uriField = RegExp(r'URI="([^"]+)"');
  static final _knownExtension = RegExp(r'\.(m4s|mp4|aac|m4a|ts)$');

  void close() {
    _closed = true;
    _expiry?.cancel();
    _opening.clear();
    _client.close(force: true);
  }

  void prefetch(Duration start, OpeningPlanner planner) {
    if (_closed || _expiry != null) return;
    _expiry = Timer(const Duration(minutes: 1), _opening.clear);
    for (final name in _resources.keys.take(2).toList()) {
      _warm(name, start, planner).ignore();
    }
  }

  Future<void> _warm(String name, Duration start, OpeningPlanner planner) async {
    final text = await _getPlaylist(name, _resources[name]!);
    if (_closed || !_expiry!.isActive || text.contains('BYTERANGE')) return;
    final names = <String>[];
    final durations = <double>[];
    double? duration;
    for (final line in const LineSplitter().convert(text)) {
      if (line.startsWith('#EXT-X-MAP:')) {
        if (names.isNotEmpty) return;
        names.add(Uri.parse(_uriField.firstMatch(line)![1]!).pathSegments.last);
        durations.add(0);
      } else if (line.startsWith('#EXTINF:')) {
        duration = double.tryParse(line.substring(8).split(',').first);
      } else if (line.startsWith(base)) {
        if (duration == null || !duration.isFinite || duration <= 0) return;
        names.add(line.substring(base.length));
        durations.add(duration);
        duration = null;
      }
    }
    for (final index in planner(durations, start).take(5)) {
      if (index < 0 || index >= names.length) continue;
      final key = names[index];
      _opening.putIfAbsent(key, () => _fetchOpening(_resources[key]!));
    }
  }

  Future<_Fragment?> _fetchOpening(Uri uri) async {
    var reserved = 0;
    try {
      final (_, response) = await _open(uri, 'GET', null);
      final length = response.contentLength;
      if (_closed || response.statusCode != 200 || length <= 0 || length > _limit - _reserved) {
        await response.listen(null).cancel();
        return null;
      }
      _reserved += length;
      reserved = length;
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(_timeout)) {
        if (_closed || bytes.length + chunk.length > length) return null;
        bytes.add(chunk);
      }
      if (bytes.length != length) return null;
      final fragment = _Fragment(bytes.takeBytes(), response.headers.contentType);
      reserved = 0;
      return fragment;
    } catch (_) {
      return null;
    } finally {
      _reserved -= reserved;
    }
  }

  static Uri _trusted(Uri uri) {
    if (uri.scheme != 'https' ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty ||
        !uri.host.endsWith('.googlevideo.com')) {
      throw const FormatException('Invalid playlist origin');
    }
    return uri;
  }

  String rewrite(String text, Uri origin, {required bool master}) {
    if (!text.startsWith('#EXTM3U') ||
        (!master && !text.contains('#EXT-X-ENDLIST'))) {
      throw const FormatException('Incomplete VOD playlist');
    }
    final extension = text.contains('#EXT-X-MAP:') ? 'm4s' : 'ts';
    final additions = <String, Uri>{};
    String local(String value, String suffix) {
      final uri = _trusted(origin.resolve(value));
      final ext = master
          ? suffix
          : _knownExtension.firstMatch(uri.path)?[1] ?? suffix;
      final name = '${_resources.length + additions.length}.$ext';
      additions[name] = uri;
      return '$base$name';
    }

    final result = StringBuffer();
    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXT-X-KEY:') ||
          line.startsWith('#EXT-X-SESSION-KEY:')) {
        throw const FormatException('Unsupported encrypted playlist');
      }
      if (!line.startsWith('#')) {
        result.writeln(local(line, master ? 'm3u8' : extension));
      } else if (line.contains('URI=')) {
        final field = _uriField.firstMatch(line);
        if (field == null ||
            !(master
                ? line.startsWith('#EXT-X-MEDIA:')
                : line.startsWith('#EXT-X-MAP:'))) {
          throw const FormatException('Unsupported playlist resource');
        }
        final url = local(field[1]!, master ? 'm3u8' : 'mp4');
        result.writeln(line.replaceRange(field.start, field.end, 'URI="$url"'));
      } else {
        result.writeln(line);
      }
    }
    _resources.addAll(additions);
    return result.toString();
  }

  Future<(Uri, HttpClientResponse)> _open(
    Uri uri,
    String method,
    String? range,
  ) async {
    for (var redirects = 0; redirects <= 3; redirects++) {
      final request = await _client.openUrl(method, uri).timeout(_timeout);
      request.followRedirects = false;
      request.headers.set(
        'User-Agent',
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
      );
      request.headers.set('Referer', 'https://www.youtube.com/');
      request.headers.set('Origin', 'https://www.youtube.com');
      request.headers.set('Accept-Encoding', 'identity');
      if (range != null) request.headers.set('Range', range);
      final response = await request.close().timeout(_timeout);
      WindowsDiagnostics.record('hls.upstream', {'status': response.statusCode,
        'kind': uri.path.contains('m3u8') ? 'playlist' : 'resource'});
      if (!response.isRedirect) return (uri, response);
      final location = response.headers.value('location');
      await response.listen(null).cancel();
      if (location == null) break;
      uri = _trusted(uri.resolve(location));
    }
    throw const HttpException('Invalid playlist redirect');
  }

  Future<String> _playlist(Uri uri) async {
    final (origin, response) = await _open(uri, 'GET', null);
    if (response.statusCode != 200) {
      await response.listen(null).cancel();
      throw const HttpException('Playlist unavailable');
    }
    var bytes = 0;
    final text = await response
        .timeout(_timeout)
        .map((chunk) {
          bytes += chunk.length;
          if (bytes > 4 * 1024 * 1024) {
            throw const FormatException('Playlist too large');
          }
          return chunk;
        })
        .transform(utf8.decoder)
        .join();
    return rewrite(text, origin, master: false);
  }

  Future<String> _getPlaylist(String name, Uri uri) async {
    final playlist = _playlists.putIfAbsent(name, () => _playlist(uri));
    try {
      return await playlist;
    } catch (_) {
      if (_playlists[name] == playlist) _playlists.remove(name);
      rethrow;
    }
  }

  Future<void> serve(HttpRequest request) async {
    final name = request.uri.pathSegments.last;
    final uri = _resources[name];
    final response = request.response;
    if (uri == null) {
      response.statusCode = HttpStatus.notFound;
      return;
    }
    if (name.endsWith('.m3u8')) {
      LocalHlsServer._playlist(response, await _getPlaylist(name, uri));
      return;
    }
    final range = request.headers.value('range');
    if (range != null && !RegExp(r'^bytes=\d+-\d*$').hasMatch(range)) {
      response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      return;
    }
    final fragment = await _opening[name];
    if (_closed) return;
    if (fragment != null) {
      fragment.serve(request, range);
      return;
    }
    final (_, upstream) = await _open(uri, request.method, range);
    response.statusCode = upstream.statusCode;
    for (final header in [
      'content-type',
      'content-length',
      'content-range',
      'accept-ranges',
    ]) {
      final value = upstream.headers.value(header);
      if (value != null) response.headers.set(header, value);
    }
    await response.addStream(upstream.timeout(_timeout));
  }
}

class _Fragment {
  const _Fragment(this.bytes, this.type);
  final Uint8List bytes;
  final ContentType? type;

  void serve(HttpRequest request, String? range) {
    final response = request.response;
    final parts = range?.substring(6).split('-');
    final start = parts == null ? 0 : int.tryParse(parts.first) ?? -1;
    final last = parts == null || parts.last.isEmpty
        ? bytes.length - 1 : min(int.tryParse(parts.last) ?? -1, bytes.length - 1);
    if (start < 0 || start > last) {
      response.statusCode = 416;
      response.headers.set('Content-Range', 'bytes */${bytes.length}');
      return;
    }
    if (range != null) {
      response.statusCode = 206;
      response.headers.set('Content-Range', 'bytes $start-$last/${bytes.length}');
    }
    response.headers.set('Accept-Ranges', 'bytes');
    response.headers.contentType = type;
    response.contentLength = last - start + 1;
    if (request.method == 'GET') response.add(Uint8List.sublistView(bytes, start, last + 1));
  }
}
