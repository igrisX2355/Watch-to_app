import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../models/models.dart';
import 'stream_resolver.dart';
import 'hls_server_io.dart';
import 'media_range_proxy.dart';
import 'diagnostics.dart';

typedef DesktopControl = ({
  bool playing,
  double rate,
  double baseRate,
  double volume,
  int revision,
});

Map<String, Object> command(DesktopControl control, int? seek) => {
  'playing': control.playing,
  'rate': control.rate,
  'base_rate': control.baseRate,
  'revision': control.revision,
  'volume': control.volume,
  'seek': ?seek,
};

abstract class DesktopPlayer {
  bool closed = false;
  List<String> qualities = const [];
  Future<void> open(
    VideoItem video,
    String quality,
    DesktopControl control,
    int? start,
  );
  Future<void> update(DesktopControl control, int? seek);
  Future<Map<String, dynamic>?> poll();
  Widget view(BoxFit fit);
  Future<void> close();
}

class GstPlayer extends DesktopPlayer {
  GstPlayer(this.resolver, this.mode);
  final String mode;
  int resolveMs = 0;
  final clock = Stopwatch();
  int? acquiredMs;
  int? advancingMs;
  final StreamResolver resolver;
  static const _channel = MethodChannel('watchto/player');
  int? _texture;
  HttpServer? _server;
  final _hlsRoutes = <String>[];
  MediaRangeProxy? _proxy;
  Size size = const Size(16, 9);

  Future<List<String>> _masters(List<String> playlists, {Uri? vod}) async {
    if (vod != null) {
      await LocalHlsServer.ensureStarted();
      if (closed) throw StateError('CANCELLED');
      try {
        for (final playlist in playlists) {
          _hlsRoutes.add(LocalHlsServer.register(playlist, vod: vod));
        }
        return List.of(_hlsRoutes);
      } catch (_) {
        for (final route in _hlsRoutes) {
          LocalHlsServer.release(route);
        }
        _hlsRoutes.clear();
        rethrow;
      }
    }
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    if (closed) {
      await server.close(force: true);
      throw StateError('CANCELLED');
    }
    _server = server;
    final random = Random.secure();
    final paths = {
      for (final playlist in playlists)
        '/${base64Url.encode(List.generate(18, (_) => random.nextInt(256)))}.m3u8':
            utf8.encode(playlist),
    };
    server.listen((request) {
      final response = request.response;
      final bytes = paths[request.uri.path];
      if (bytes == null || !const {'GET', 'HEAD'}.contains(request.method)) {
        response.statusCode = HttpStatus.notFound;
      } else {
        response.headers.contentType = ContentType(
          'application',
          'vnd.apple.mpegurl',
        );
        response.contentLength = bytes.length;
        if (request.method == 'GET') response.add(bytes);
      }
      response.close().ignore();
    });
    return [
      for (final path in paths.keys) 'http://127.0.0.1:${server.port}$path',
    ];
  }

  @override
  Future<void> open(
    VideoItem video,
    String quality,
    DesktopControl control,
    int? start,
  ) async {
    clock.start();
    WindowsDiagnostics.record('playback.resolve', {'phase': 'start', 'mode': mode});
    final data = await resolver.desktopSource(video, quality);
    resolveMs = clock.elapsedMilliseconds;
    WindowsDiagnostics.record('playback.resolve', {'phase': 'complete', 'durationUs': resolveMs * 1000});
    if (closed) return;
    qualities = (data['qualities'] as List?)?.cast<String>() ?? const [];
    final master = data['hlsMaster'] as String?;
    WindowsDiagnostics.record('playback.open', {'mode': mode, 'kind': master == null ? 'progressive' : 'hls'});
    final url = data['streamUrl'] as String?;
    var audio = data['audioUrl'] as String?;
    for (final link in [url, ?audio]) {
      final uri = Uri.tryParse(link ?? '');
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw StreamFailure.invalidPlayer;
      }
    }
    final alternatives = <Map<String, dynamic>>[];
    if (master != null &&
        quality != 'Auto' &&
        mode != 'software' &&
        data['isLive'] != true &&
        !video.isLive &&
        data['ladder'] is List &&
        (data['ladder'] as List).length == 1 &&
        data['alternatives'] is List) {
      for (final variant in data['alternatives'] as List) {
        if (variant is Map<String, dynamic> && variant['hlsMaster'] is String) {
          alternatives.add(Map.of(variant));
        }
      }
    }
    final live = video.isLive || data['isLive'] == true;
    final googleMedia =
        video.fromYouTube && Uri.parse(url!).host.endsWith('.googlevideo.com');
    if (master == null && googleMedia && !live) {
      final proxy = await MediaRangeProxy.start(url, audio);
      if (closed) {
        proxy.close();
        return;
      }
      _proxy = proxy;
      if (audio != null) audio = proxy.urls.last;
    }
    final routes = master == null
        ? [_proxy?.urls.first ?? url!]
        : await _masters([
            master,
            for (final choice in alternatives)
              choice.remove('hlsMaster') as String,
          ], vod: googleMedia && !live ? Uri.parse(url) : null);
    final source = {
      'uri': routes.first,
      'audio': audio,
      'live': live,
      'bitrate': max(0, (data['bitrate'] as num?)?.toInt() ?? 0),
      'mode': mode,
      if ((quality == 'Auto' || alternatives.isNotEmpty) &&
          data['ladder'] != null)
        'ladder': data['ladder'],
      if (alternatives.isNotEmpty)
        'alternatives': [
          for (final (index, choice) in alternatives.indexed)
            {'uri': routes[index + 1], 'rendition': choice},
        ],
      'control': command(control, start),
    };
    if (closed) return;
    final texture = await _channel.invokeMethod<int>('gstOpen', [
      jsonEncode(source),
      mode == 'software',
    ]);
    if (texture == null) throw StreamFailure.runtime;
    if (closed) return _channel.invokeMethod<void>('detach', [texture]);
    _texture = texture;
  }

  @override
  Future<void> update(DesktopControl control, int? seek) =>
      _channel.invokeMethod<void>('gstControl', [
        _texture,
        jsonEncode(command(control, seek)),
      ]);

  @override
  Future<Map<String, dynamic>?> poll() async {
    final values = await _channel.invokeListMethod<dynamic>('gstStatus', [
      _texture,
    ]);
    if (values == null) throw StreamFailure.runtime;
    final event = jsonDecode(values.first as String) as Map<String, dynamic>;
    WindowsDiagnostics.record('playback.status', event.cast<String, Object?>());
    if (event['error'] != null && _proxy?.failure != null) {
      event['error'] = const [401, 403].contains(_proxy!.failure)
          ? 'DENIED'
          : 'TRANSPORT';
    }
    event['adapter'] = values[1];
    event['driver'] = values[2];
    event['acquired'] = values[3];
    event['skipped'] = values.length > 4 ? values[4] : 0;
    if (values[3] > 0) acquiredMs ??= clock.elapsedMilliseconds;
    if (event['playing'] == true && event['position'] > 0) {
      advancingMs ??= clock.elapsedMilliseconds;
    }
    return event;
  }

  @override
  Widget view(BoxFit fit) => FittedBox(
    fit: fit,
    clipBehavior: Clip.hardEdge,
    child: SizedBox.fromSize(
      size: size,
      child: Texture(textureId: _texture!),
    ),
  );

  @override
  Future<void> close() async {
    closed = true;
    final texture = _texture;
    _texture = null;
    _proxy?.close();
    for (final route in _hlsRoutes) {
      LocalHlsServer.release(route);
    }
    _hlsRoutes.clear();
    await _server?.close(force: true);
    if (texture != null) await _channel.invokeMethod<void>('detach', [texture]);
  }
}

String desktopError(String code) => switch (code) {
  'RENDERER' => 'Video display failed. Try Compatibility in Player settings.',
  'DENIED' => 'The media server denied playback.',
  'TRANSPORT' => 'The player could not read the stream.',
  'DECODER' => 'The player could not decode this video format.',
  'TIMEOUT' => 'The player stopped responding.',
  'SEEK' => 'This stream does not support that seek or playback speed.',
  'PLUGIN' || 'RUNTIME' => StreamFailure.runtime.message,
  'AUDIO' => 'The audio output could not be opened.',
  _ => 'Player initialization failed.',
};
