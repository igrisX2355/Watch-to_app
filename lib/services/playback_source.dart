import 'dart:async';
import 'dart:io';

import 'package:media_kit/media_kit.dart';

import 'native_stub.dart' if (dart.library.ffi) 'native_core.dart';

class PlaybackSource {
  PlaybackSource._(
    this.url, {
    required this.nativeUrl,
    this.audioUrl,
    this.dash,
    this.name,
    this.qualities = const [],
  });

  final String url;
  final String nativeUrl;
  bool get isHls => Uri.parse(url).path.toLowerCase().endsWith('.m3u8');
  final String? audioUrl;

  /// Full DASH MPD document (indexed audio+video segments). When present it is
  /// the preferred source and is written to a temp file for libmpv.
  final String? dash;
  final String? name;
  final List<String> qualities;
  bool get isDash => dash != null;
  Directory? _dashDir;

  bool keyframeJump(Duration from, Duration target, Duration buffered) {
    if (!Uri.parse(url).path.toLowerCase().endsWith('.m3u8')) return false;
    if ((target - from).abs() < const Duration(seconds: 8)) return false;
    return target < from || target > buffered;
  }

  Future<void> seek(Player player, Duration target) async {
    final native = player.platform;
    final snapshot = player.state;
    if (native is NativePlayer &&
        !snapshot.completed &&
        keyframeJump(snapshot.position, target, snapshot.buffer)) {
      await native.command([
        'seek',
        '${target.inMilliseconds / 1000}',
        'absolute+keyframes',
      ]);
    } else {
      await player.seek(target);
    }
  }

  void release() {
    final dir = _dashDir;
    _dashDir = null;
    if (dir != null) {
      dir.delete(recursive: true).ignore();
    }
  }

  static Future<void> initialize(Player player) async {
    await NativeCore.initializeStreams(player);
  }

  static String? deliveryError(int status) => switch (status) {
    0 => null,
    401 || 403 => 'Media server denied playback (HTTP $status)',
    _ => 'Media delivery failed (HTTP $status)',
  };

  static String? takeError(Player player) =>
      deliveryError(NativeCore.takeStreamStatus(player));

  static Future<void> dispose(Player player) async {
    try {
      await player.dispose();
    } finally {
      NativeCore.takeStreamStatus(player);
    }
  }

  factory PlaybackSource.fromMap(Map<String, dynamic> data) {
    String mediaUrl(Object? value) {
      if (value is! String ||
          !value.startsWith('https://') ||
          value.contains(RegExp(r'[\x00-\x20\x7f]'))) {
        throw const FormatException('Missing or invalid media URL');
      }
      final uri = Uri.tryParse(value);
      if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
        throw const FormatException('Missing or invalid media URL');
      }
      if (uri.host.endsWith('.googlevideo.com') &&
          uri.path == '/videoplayback') {
        if (uri.port != 443) throw const FormatException('Invalid media port');
        return value.replaceFirst('https://', 'watchto://');
      }
      return value;
    }

    final nativeUrl = data['streamUrl'] as String?;
    if (nativeUrl == null) throw const FormatException('Missing media URL');
    return PlaybackSource._(
      mediaUrl(nativeUrl),
      nativeUrl: nativeUrl,
      audioUrl: data['audioUrl'] == null ? null : mediaUrl(data['audioUrl']),
      dash: data['dashUrl'] as String?,
      name: data['id'] as String?,
      qualities:
          (data['qualities'] as List?)?.whereType<String>().toList() ??
          const [],
    );
  }

  static Future<PlaybackSource> fromResolved(
    Map<String, dynamic> data, {
    bool live = false,
  }) async => PlaybackSource.fromMap(data);

  Future<void> open(
    Player player, {
    required bool Function() current,
    Duration? start,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (!current()) return;
    final failure = Completer<void>();
    final errors = player.stream.error.listen((message) {
      if (current() && message.isNotEmpty && !failure.isCompleted) {
        failure.completeError(StateError('Could not decode media'));
      }
    });
    var active = true;
    try {
      await Future.any([
        failure.future,
        _openTracks(player, () => active && current(), start),
      ]).timeout(timeout);
    } finally {
      active = false;
      await errors.cancel();
    }
  }

  Future<void> _openTracks(
    Player player,
    bool Function() current,
    Duration? start,
  ) async {
    const timeout = Duration(seconds: 15);
    final mpd = dash;
    if (mpd != null) {
      final dir = await Directory.systemTemp.createTemp('watchto_dash');
      final file = File('${dir.path}/stream.mpd');
      try {
        if (!current()) return;
        await file.writeAsString(mpd);
        if (!current()) return;
        _dashDir = dir;
      } finally {
        if (_dashDir != dir) await dir.delete(recursive: true);
      }
      NativeCore.takeStreamStatus(player);
      await player
          .open(
            Media(Uri.file(file.path).toString(), start: start),
            play: false,
          )
          .timeout(timeout);
    } else if (url.startsWith('watchto://')) {
      await player.stop().timeout(timeout);
      if (!current()) return;
      NativeCore.takeStreamStatus(player);
      await player.pause().timeout(timeout);
      if (!current()) return;
      await NativeCore.loadStream(player, url).timeout(timeout);
    } else {
      NativeCore.takeStreamStatus(player);
      await player.open(Media(url, start: start), play: false).timeout(timeout);
    }
    if (!current()) return;
    if (Uri.parse(url).path.toLowerCase().endsWith('.m3u8')) {
      final platform = player.platform;
      if (platform is NativePlayer) {
        await platform.command(['set', 'vid', '1']);
        if (!current()) return;
        await platform.command(['set', 'aid', '1']);
      }
    }
    if ((player.state.width ?? 0) <= 0) {
      await player.stream.width
          .timeout(timeout)
          .firstWhere((width) => (width ?? 0) > 0);
    }
    final audio = audioUrl;
    if (!current() || audio == null || dash != null) return;
    await player.setAudioTrack(AudioTrack.uri(audio)).timeout(timeout);
    if (!current()) return;
    if (player.state.audioParams.sampleRate == null) {
      await player.stream.audioParams
          .timeout(timeout)
          .firstWhere((params) => params.sampleRate != null);
    }
  }
}
