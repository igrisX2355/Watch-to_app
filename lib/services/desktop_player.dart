import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart';

import '../models/models.dart';
import 'stream_resolver.dart';

typedef DesktopControl = ({
  bool playing,
  double rate,
  double volume,
  int revision,
});

Map<String, Object> command(DesktopControl control, int? seek) => {
  'playing': control.playing,
  'rate': control.rate,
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
  GstPlayer(this.resolver);
  final StreamResolver resolver;
  static const _channel = MethodChannel('watchto/player');
  int? _texture;
  HttpServer? _server;
  Size size = const Size(16, 9);

  Future<String> _master(String text) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    if (closed) {
      await server.close(force: true);
      throw StateError('CANCELLED');
    }
    _server = server;
    final random = Random.secure();
    final path =
        '/${base64Url.encode(List.generate(18, (_) => random.nextInt(256)))}.m3u8';
    final bytes = utf8.encode(text);
    server.listen((request) {
      final response = request.response;
      if (request.uri.path != path ||
          !const {'GET', 'HEAD'}.contains(request.method)) {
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
    return 'http://127.0.0.1:${server.port}$path';
  }

  @override
  Future<void> open(
    VideoItem video,
    String quality,
    DesktopControl control,
    int? start,
  ) async {
    final data = await resolver.desktopSource(video, quality);
    if (closed) return;
    qualities = (data['qualities'] as List?)?.cast<String>() ?? const [];
    final master = data['hlsMaster'] as String?;
    final url = data['streamUrl'] as String?;
    final audio = data['audioUrl'] as String?;
    for (final link in [url, ?audio]) {
      final uri = Uri.tryParse(link ?? '');
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw StreamFailure.invalidPlayer;
      }
    }
    final source = {
      'uri': master == null ? url : await _master(master),
      'audio': audio,
      'live': video.isLive || data['isLive'] == true,
      'bitrate': max(0, (data['bitrate'] as num?)?.toInt() ?? 0),
      'control': command(control, start),
    };
    if (closed) return;
    final texture = await _channel.invokeMethod<int>('gstOpen', [
      jsonEncode(source),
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
    final text = await _channel.invokeMethod<String>('gstStatus', [_texture]);
    if (text == null) throw StreamFailure.runtime;
    return jsonDecode(text) as Map<String, dynamic>;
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
    await _server?.close(force: true);
    if (texture != null) await _channel.invokeMethod<void>('detach', [texture]);
  }
}

class OfficialPlayer extends DesktopPlayer {
  final controller = WebviewController();
  static const _host = 'app.watchto.watchto';
  static const _origin = 'https://$_host';
  Map<String, Object>? _pending;
  bool _started = false;

  @override
  Future<void> open(
    VideoItem video,
    String quality,
    DesktopControl control,
    int? start,
  ) async {
    if (!RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(video.id)) {
      throw StreamFailure.invalidPlayer;
    }
    await controller.initialize();
    if (closed) return;
    await controller.addVirtualHostNameMapping(
      _host,
      '${File(Platform.resolvedExecutable).parent.path}\\player',
      WebviewHostResourceAccessKind.deny,
    );
    _pending = command(control, start);
    await controller.loadUrl('$_origin/index.html?id=${video.id}');
  }

  @override
  Future<void> update(DesktopControl control, int? seek) async {
    _pending = command(control, seek ?? _pending?['seek'] as int?);
  }

  @override
  Future<Map<String, dynamic>?> poll() async {
    final pending = _pending;
    final data = await controller.executeScript(
      'location.origin === "$_origin" ? window.sample?.(${jsonEncode(pending)}) : null',
    );
    if (data == null) {
      if (_started) throw StreamFailure.invalidPlayer;
      return null;
    }
    if (data['ready'] == true) {
      _started = true;
      if (identical(pending, _pending)) _pending = null;
    }
    return Map<String, dynamic>.from(data as Map);
  }

  @override
  Widget view(BoxFit fit) => Webview(controller);

  @override
  Future<void> close() async {
    closed = true;
    await controller.dispose();
  }
}

String desktopError(String code) => switch (code) {
  'YT_153' => 'YouTube could not verify the app identity (153).',
  'YT_101' || 'YT_150' => 'The owner does not allow embedded playback.',
  'YT_100' => 'This YouTube video is private or unavailable.',
  'YT_2' => 'Invalid YouTube video ID.',
  'YT_5' => 'YouTube could not decode this video.',
  'DENIED' => 'The media server denied playback.',
  'TRANSPORT' => 'GStreamer could not read the stream.',
  'DECODER' => 'GStreamer could not decode the stream.',
  'TIMEOUT' => 'The player stopped responding.',
  'SEEK' => 'This stream does not support that seek or playback speed.',
  _ => 'Player initialization failed ($code).',
};
