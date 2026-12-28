import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:media_kit/media_kit.dart';
import 'package:flutter/foundation.dart';

import 'media_range_proxy.dart';
import 'playback_relay.dart';
import 'room_player.dart';
import 'hls_server_io.dart';
import 'native_stub.dart' if (dart.library.ffi) 'native_core.dart';

class PlaybackBuffer {
  const PlaybackBuffer({required this.live, required this.highRate, this.bitrate = 0});

  final bool live;
  final bool highRate;
  final int bitrate;

  Map<String, String> properties(double speed, {required bool starting}) {
    final rate = speed.isFinite ? speed.clamp(0.45, 2.1) : 1.0;
    final forward = (45 * rate).ceil();
    final bytes = live
        ? 24 << 20
        : highRate
        ? (bitrate * forward * 11 ~/ 80).clamp(192 << 20, 512 << 20)
        : 96 << 20;
    return {
      'demuxer-max-bytes': '$bytes',
      'cache-secs': live ? '8' : '$forward',
      'demuxer-readahead-secs': live ? '4' : '${(30 * rate).ceil()}',
      'cache-pause-wait': live ? '0.5' : '${(starting ? 2 : 3) * rate}',
    };
  }
}

class PlaybackSource {
  PlaybackSource._(
    this.url, {
    required this.nativeUrl,
    this.audioUrl,
    this.nativeAudioUrl,
    this.dash,
    this.name,
    this.qualities = const [],
    this.highFrameRate = false,
    this.bitrate = 0,
    this.localMaster = false,
    this._proxy,
    this._relay,
  });

  final String url;
  final String nativeUrl;
  bool get isHls => Uri.parse(nativeUrl).path.toLowerCase().endsWith('.m3u8');
  final String? audioUrl;
  final String? nativeAudioUrl;

  final String? dash;
  final String? name;
  final List<String> qualities;
  final bool highFrameRate;
  final int bitrate;
  final bool localMaster;
  bool get isDash => dash != null;
  bool get isEdl => url.startsWith('edl://');
  final MediaRangeProxy? _proxy;
  final PlaybackRelay? _relay;
  final _appliedBuffer = <String, String>{};

  Future<void> configureBuffer(Player player, {
    required bool live,
    required double rate,
    required bool starting,
    required bool Function() current,
  }) async {
    final native = player.platform;
    if (!Platform.isWindows) return;
    final policy = PlaybackBuffer(live: live, highRate: highFrameRate, bitrate: bitrate);
    for (final setting in policy.properties(rate, starting: starting).entries) {
      if (!current()) return;
      if (_appliedBuffer[setting.key] == setting.value) continue;
      if (native is RoomPlayer) {
        await native.configure({setting.key: setting.value});
      } else if (native is NativePlayer) {
        await native.setProperty(setting.key, setting.value);
      }
      _appliedBuffer[setting.key] = setting.value;
    }
  }
  int get _status => _relay?.failure ?? _proxy?.failure ?? 0;
  String? get deliveryFailure => deliveryError(_status);
  bool get denied => const {401, 403, 429}.contains(_status);
  bool get canRefreshDelivery =>
      const {404, 410, 598, 599}.contains(_status);

  bool keyframeJump(Duration from, Duration target, Duration buffered) {
    if (!isHls) return false;
    if ((target - from).abs() < const Duration(seconds: 8)) return false;
    return target < from || target > buffered;
  }

  Future<void> seek(Player player, Duration target) async {
    final native = player.platform;
    final snapshot = player.state;
    if (native is RoomPlayer) {
      return native.seekTo(target, keyframes: !snapshot.completed && keyframeJump(snapshot.position, target, snapshot.buffer));
    }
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
    _relay?.close();
    if (localMaster && _relay == null) LocalHlsServer.release(url);
    _proxy?.close();
  }

  static Future<void> initialize(Player player) async {
    await NativeCore.initializeStreams(player);
  }

  static String? deliveryError(int status) => switch (status) {
    0 => null,
    401 || 403 => 'Media server denied playback (HTTP $status)',
    598 => 'Media transport rejected an invalid byte range',
    599 => 'Media transport could not reach the upstream server',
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
    final media = mediaUrl(nativeUrl);
    final audioUrl = data['audioUrl'] == null
        ? null
        : mediaUrl(data['audioUrl']);
    return PlaybackSource._(
      media,
      nativeUrl: nativeUrl,
      nativeAudioUrl: data['audioUrl'] as String?,
      audioUrl: audioUrl,
      dash: data['dashUrl'] as String?,
      name: data['id'] as String?,
      bitrate: data['source'] == 'rust-tracks' || data['source'] == 'rust-hls'
          ? (data['bitrate'] as num?)?.clamp(0, 1000000000).toInt() ?? 0
          : 0,
      highFrameRate:
          data['fps'] is num &&
          data['fps'] >= 59 &&
          (data['source'] == 'rust-tracks' || data['source'] == 'rust-hls' ||
              (int.tryParse('${data['quality']}'.split('p').first) ?? 0) >= 1440),
      qualities:
          (data['qualities'] as List?)?.whereType<String>().toList() ??
          const [],
    );
  }

  static String _edlPart(String uri) => '%${utf8.encode(uri).length}%$uri';

  static String _edl(String video, String audio) =>
      'edl://!no_clip;!no_chapters;${_edlPart(video)};'
      '!new_stream;!no_clip;!no_chapters;${_edlPart(audio)}';

  static Future<PlaybackSource> fromResolved(
    Map<String, dynamic> data, {
    bool live = false,
    bool? windowsEdl,
    Duration start = Duration.zero,
    Future<PlaybackRelay> Function(Map<String, Object>)? prepareRelay,
  }) async {
    final source = PlaybackSource.fromMap(data);
    if (data['videoItag'] is int) debugPrint(formatSummary(data));
    if (!(windowsEdl ?? Platform.isWindows)) return source;
    if (data['source'] == 'rust-tracks' || data['source'] == 'rust-hls') {
      final audio = source.isHls ? data['hlsAudio'] : source.nativeAudioUrl;
      final relay = await (prepareRelay ?? NativeCore.prepareRelay)({
        'video': source.nativeUrl,
        if (audio is String) 'audio': audio,
        'hls': source.isHls,
        'live': live || data['isLive'] == true,
        'highRate': source.highFrameRate,
        'bitrate': source.bitrate,
        'startMs': start.inMilliseconds,
      });
      final local = relay.urls;
      final split = local.length == 2;
      return PlaybackSource._(
        split ? _edl(local.first, local.last) : local.first,
        nativeUrl: source.nativeUrl,
        nativeAudioUrl: source.nativeAudioUrl,
        audioUrl: split ? local.last : null,
        name: source.name,
        qualities: source.qualities,
        highFrameRate: source.highFrameRate,
        bitrate: source.bitrate,
        localMaster: source.isHls,
        relay: relay,
      );
    }
    final master = data['hlsMaster'];
    if (source.isHls && master is String) {
      await LocalHlsServer.ensureStarted();
      final vod =
          !live && data['isLive'] != true && data['source'] == 'windows-hls';
      final paired = data['hlsAudio'];
      String? index;
      if (!vod &&
          !live &&
          data['isLive'] != true &&
          paired is String &&
          paired.isNotEmpty &&
          (int.tryParse('${data['quality']}'.split('p').first) ?? 0) >= 1440) {
        try {
          index = await LocalHlsServer.registerHighResolution(
            source.nativeUrl,
            paired,
          );
        } on FormatException {
          debugPrint('Using native HLS for a non-fragmented playlist');
        } on IOException {
          debugPrint('Could not fetch the fragment index; using native HLS');
        } on TimeoutException {
          debugPrint('Fragment index timed out; using native HLS');
        }
      }
      return PlaybackSource._(
        index ??
            LocalHlsServer.register(
              master,
              vod: vod ? Uri.parse(source.nativeUrl) : null,
            ),
        nativeUrl: source.nativeUrl,
        name: source.name,
        qualities: source.qualities,
        highFrameRate: source.highFrameRate,
        localMaster: true,
      );
    }
    if (source.isHls) return source;
    final audio = live ? null : source.nativeAudioUrl;
    if (audio == null && !source.url.startsWith('watchto://')) return source;
    final proxy = await MediaRangeProxy.start(source.nativeUrl, audio);
    return source.throughProxy(proxy);
  }

  PlaybackSource throughProxy(MediaRangeProxy proxy) {
    final local = proxy.urls;
    final split = local.length == 2;
    return PlaybackSource._(
      split ? _edl(local.first, local.last) : local.first,
      nativeUrl: nativeUrl,
      nativeAudioUrl: split ? nativeAudioUrl : null,
      audioUrl: split ? local.last : null,
      name: name,
      qualities: qualities,
      highFrameRate: highFrameRate,
      proxy: proxy,
    );
  }

  static String formatSummary(Map<String, dynamic> data) {
    final fields = <String>[];
    for (final key in [
      'videoItag',
      'resolution',
      'fps',
      'codec',
      'mime',
      'bitrate',
      'audioItag',
      'audioCodec',
      'videoRanges',
      'audioRanges',
    ]) {
      final value = data[key];
      if (value is int ||
          (value is List &&
              value.length == 4 &&
              value.every((part) => part is int)) ||
          (value is String &&
              RegExp(r'^[A-Za-z0-9./_-]{1,64}$').hasMatch(value))) {
        fields.add('$key=$value');
      }
    }
    return 'Resolved ${fields.join(' ')}';
  }

  static String mpvError(String message) {
    final text = message.toLowerCase().replaceAll(RegExp(r'\S+://\S+'), '');
    if (text.contains('http') || text.contains('network')) {
      return 'Media delivery failed';
    }
    if (text.contains('decod') || text.contains('codec')) {
      return 'Media decoder failed';
    }
    return 'libmpv could not play the media';
  }

  Future<bool> stoppedAfterError(Player player) async {
    final native = player.platform;
    if (native is! NativePlayer) return true;
    try {
      return await native.getProperty('idle-active') == 'yes';
    } catch (_) {
      return false;
    }
  }

  Future<void> open(
    Player player, {
    required bool Function() current,
    bool live = false,
    double rate = 1,
    Duration? start,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (!current()) return;
    _appliedBuffer.clear();
    await configureBuffer(player, live: live, rate: rate, starting: true, current: current);
    if (!current()) return;
    if (localMaster && _relay == null && !live) LocalHlsServer.prefetch(url, start ?? Duration.zero);
    final tracks = _relay?.urls ?? _proxy?.urls;
    if (!isEdl || tracks == null) {
      return _open(player, current, start, timeout, live: live);
    }
    final probe = timeout > const Duration(seconds: 12)
        ? const Duration(seconds: 6)
        : timeout ~/ 2;
    try {
      await _open(player, current, start, probe, live: live);
    } on TimeoutException {
      if (!current()) return;
      final failure = deliveryFailure;
      if (failure != null) throw PlaybackFailure(failure);
      debugPrint('EDL startup stalled; opening the same tracks separately');
      final split = PlaybackSource._(
        tracks.first,
        nativeUrl: nativeUrl,
        audioUrl: audioUrl,
        nativeAudioUrl: nativeAudioUrl,
        proxy: _proxy,
        relay: _relay,
      );
      await split._open(player, current, start, timeout - probe, live: live);
    }
  }

  Future<void> _open(
    Player player,
    bool Function() current,
    Duration? start,
    Duration timeout, {
    required bool live,
  }) async {
    if (!current()) return;
    final failure = Completer<void>();
    Timer? check;
    var active = true;
    var submitted = false;
    String? diagnostic;
    final errors = player.stream.error.listen((message) {
      if (!current() || message.isEmpty || failure.isCompleted) return;
      diagnostic = mpvError(message);
      check ??= Timer(const Duration(milliseconds: 350), () async {
        check = null;
        if (!active || !current() || !submitted) return;
        if (deliveryFailure == null && !await stoppedAfterError(player)) return;
        if (active && current() && !failure.isCompleted) {
          failure.completeError(
            PlaybackFailure(deliveryFailure ?? diagnostic!),
          );
        }
      });
    });
    try {
      await Future.any([
        failure.future,
        _openTracks(
          player,
          () => active && current(),
          start,
          () => submitted = true,
          live: live,
        ),
      ]).timeout(timeout);
    } on TimeoutException {
      final detail =
          deliveryFailure ??
          (submitted && current() && await stoppedAfterError(player)
              ? diagnostic
              : null);
      if (detail != null) throw PlaybackFailure(detail);
      final stage = !submitted
          ? 'Player load'
          : (player.state.width ?? 0) <= 0
          ? 'Video startup'
          : 'Audio startup';
      throw TimeoutException('$stage timed out', timeout);
    } finally {
      active = false;
      check?.cancel();
      await errors.cancel();
    }
  }

  Future<void> _openTracks(
    Player player,
    bool Function() current,
    Duration? start,
    VoidCallback submitted, {
    required bool live,
  }) async {
    const timeout = Duration(seconds: 15);
    final owner = player.platform;
    if (owner is RoomPlayer) {
      await owner.load(url, start, hls: isHls, live: live).timeout(timeout);
    } else if (isEdl || url.startsWith('watchto://')) {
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
    submitted();
    if (!current()) return;
    if (isHls) {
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
    if (!current()) return;
    final native = player.platform;
    if (native is NativePlayer && Platform.isWindows) {
      final decoder = await native
          .getProperty('hwdec-current')
          .catchError((_) => 'unknown');
      debugPrint(
        'libmpv ${player.state.width}x${player.state.height} hwdec=$decoder',
      );
    }
    if ((audio == null && !localMaster) || !current()) return;
    if (!isEdl && audio != null) {
      await player.setAudioTrack(AudioTrack.uri(audio)).timeout(timeout);
    }
    if (!current()) return;
    if (player.state.audioParams.sampleRate == null) {
      await player.stream.audioParams
          .timeout(timeout)
          .firstWhere((params) => params.sampleRate != null);
    }
  }
}

class PlaybackFailure implements Exception {
  const PlaybackFailure(this.message);
  final String message;
}
