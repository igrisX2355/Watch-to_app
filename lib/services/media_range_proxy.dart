import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'diagnostics.dart';

class MediaRangeProxy {
  MediaRangeProxy._(this._server, this._tracks, this._log) {
    _server.listen(
      _serve,
      onError: (Object _) => _log('proxy listener failed'),
    );
  }

  final HttpServer _server;
  final Map<String, _Track> _tracks;
  final void Function(String) _log;
  final _clients = <HttpClient>{};
  bool _closed = false;
  int? failure;

  static Future<MediaRangeProxy> start(
    String video,
    String? audio, {
    void Function(String)? log,
  }) async {
    final random = Random.secure();
    final token = List.generate(
      24,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final tracks = {
      '/$token/video': _Track(video),
      if (audio != null) '/$token/audio': _Track(audio),
    };
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return MediaRangeProxy._(
      server,
      tracks,
      log ?? (kDebugMode ? debugPrint : (_) {}),
    );
  }

  List<String> get urls => [
    for (final path in _tracks.keys) 'http://127.0.0.1:${_server.port}$path',
  ];

  void close() {
    if (_closed) return;
    _closed = true;
    for (final client in _clients) {
      client.close(force: true);
    }
    _server.close(force: true).ignore();
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    final track = _tracks[request.uri.path];
    if (_closed ||
        track == null ||
        !const {'HEAD', 'GET'}.contains(request.method)) {
      response.statusCode = HttpStatus.notFound;
      response.close().ignore();
      return;
    }
    final header = request.headers[HttpHeaders.rangeHeader]?.join(',');
    final range = RegExp(r'^bytes=(\d+)-(\d*)$')
        .firstMatch(header ?? 'bytes=0-');
    var offset = int.tryParse(range?.group(1) ?? '') ?? -1;
    final end = range?.group(2) ?? '';
    final limit = end.isEmpty ? null : int.tryParse(end) ?? -1;
    if (offset < 0 ||
        (limit != null && limit < offset) ||
        (track.length != null && offset >= track.length!)) {
      response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      if (track.length != null) {
        response.headers.set('Content-Range', 'bytes */${track.length}');
      }
      response.close().ignore();
      return;
    }
    final client = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 8)
      ..userAgent =
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';
    _clients.add(client);
    var cancelled = false;
    var started = false;
    response.done.whenComplete(() {
      cancelled = true;
      client.close(force: true);
    }).ignore();
    try {
      final name = request.uri.pathSegments.last;
      var last = limit ?? 0x7fffffffffffffff;
      const blockSize = 1024 * 1024;
      Future<Uint8List> fetch(int start, int end) =>
          _fetch(client, track, name, start, end, () => _closed || cancelled);
      Future<Uint8List>? next;
      var nextOffset = -1;
      while (!_closed && !cancelled && offset <= last) {
        final size = request.method == 'HEAD'
            ? 1
            : started
            ? blockSize
            : 65536;
        final boundary = next != null && offset < nextOffset
            ? nextOffset - 1
            : last;
        final upper = offset + min<int>(boundary - offset, size - 1);
        final Future<Uint8List> current;
        if (next != null && offset == nextOffset) {
          current = next;
          next = null;
        } else {
          current = fetch(offset, upper);
        }
        if (started && name == 'video' && next == null && upper < last) {
          nextOffset = upper + 1;
          next = fetch(nextOffset, min(last, upper + blockSize))..ignore();
        }
        final block = await current;
        if (_closed || cancelled) return;
        if (!started) {
          last = min(last, track.length! - 1);
          response.headers.set('Accept-Ranges', 'bytes');
          response.headers.set('Cache-Control', 'no-store');
          response.headers.contentType = track.type ?? ContentType.binary;
          if (header != null) {
            response.statusCode = HttpStatus.partialContent;
            response.headers.set(
              'Content-Range',
              'bytes $offset-$last/${track.length}',
            );
          }
          response.contentLength = last - offset + 1;
          started = true;
          if (request.method == 'HEAD') break;
        }
        response.add(block);
        await response.flush();
        offset += block.length;
      }
    } on _UpstreamFailure catch (error) {
      WindowsDiagnostics.record('range.upstream', {'status': error.status});
      if (!_closed && !cancelled) {
        _log('proxy failure=${error.status} offset=$offset');
        if (error.status != 416) failure ??= error.status;
        if (!started) {
          response.statusCode = error.status >= 400 && error.status < 598
              ? error.status
              : 502;
        }
      }
    } on IOException {
      return;
    } finally {
      _clients.remove(client);
      client.close(force: true);
      response.close().ignore();
    }
  }

  Future<Uint8List> _fetch(
    HttpClient client,
    _Track track,
    String name,
    int start,
    int end,
    bool Function() cancelled,
  ) async {
    for (var attempt = 1; ; attempt++) {
      if (cancelled()) throw const _UpstreamFailure(599);
      try {
        final upstream = await _request(client, track.url, start, end);
        final status = upstream.statusCode;
        _log('proxy $name bytes=$start-$end status=$status attempt=$attempt');
        if (status != 206) {
          if (status < 300) throw const _UpstreamFailure(598);
          if (status != 429 && status != 408 && status < 500) {
            throw _UpstreamFailure(status);
          }
          if (attempt == 3) throw _UpstreamFailure(status);
          await upstream.listen(null).cancel();
        } else {
          final range = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$')
              .firstMatch(upstream.headers['content-range']?.join(',') ?? '');
          final total = int.tryParse(range?.group(3) ?? '') ?? 0;
          final last = int.tryParse(range?.group(2) ?? '') ?? -1;
          final count = last - start + 1;
          if (count <= 0 ||
              range?.group(1) != '$start' ||
              last > end ||
              last >= total ||
              (track.length != null && total != track.length) ||
              (upstream.contentLength >= 0 &&
                  upstream.contentLength != count)) {
            throw const _UpstreamFailure(598);
          }
          final bytes = BytesBuilder(copy: false);
          await for (final chunk in upstream.timeout(
            const Duration(seconds: 10),
          )) {
            if (bytes.length + chunk.length > count) {
              throw const _UpstreamFailure(598);
            }
            bytes.add(chunk);
          }
          if (bytes.length == count) {
            track.length = total;
            track.type = upstream.headers.contentType;
            return bytes.takeBytes();
          }
          if (attempt == 3) throw const _UpstreamFailure(598);
        }
      } on IOException {
        if (attempt == 3) throw const _UpstreamFailure(599);
      } on TimeoutException {
        if (attempt == 3) throw const _UpstreamFailure(599);
      } on FormatException {
        throw const _UpstreamFailure(598);
      } on StateError {
        throw const _UpstreamFailure(599);
      }
      if (!cancelled()) {
        await Future<void>.delayed(Duration(milliseconds: 150 * attempt));
      }
    }
  }

  Future<HttpClientResponse> _request(
    HttpClient client,
    String url,
    int start,
    int end,
  ) async {
    var uri = Uri.parse(url);
    for (var redirects = 0; ; redirects++) {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      request.headers
        ..set('Range', 'bytes=$start-$end')
        ..set('Accept-Encoding', 'identity')
        ..set('Referer', 'https://www.youtube.com/')
        ..set('Origin', 'https://www.youtube.com');
      final upstream = await request.close().timeout(
        const Duration(seconds: 10),
      );
      if (!upstream.isRedirect) return upstream;
      final location = upstream.headers.value('location');
      await upstream.listen(null).cancel();
      if (location == null || redirects >= 4) throw const _UpstreamFailure(599);
      uri = uri.resolve(location);
      if (uri.scheme != 'https' ||
          uri.port != 443 ||
          uri.userInfo.isNotEmpty ||
          !uri.host.endsWith('.googlevideo.com') ||
          uri.path != '/videoplayback') {
        throw const _UpstreamFailure(599);
      }
    }
  }
}

class _Track {
  _Track(this.url);
  final String url;
  int? length;
  ContentType? type;
}

class _UpstreamFailure implements Exception {
  const _UpstreamFailure(this.status);
  final int status;
}
