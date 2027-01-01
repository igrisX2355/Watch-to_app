import 'dart:async';

import '../models/models.dart';
import '../utils/utils.dart';
import 'native_stub.dart' if (dart.library.ffi) 'native_core.dart';
import 'playback_source.dart';
import 'video_feed.dart';

bool nativePlayback = false;

enum StreamFailure implements Exception {
  anonymousUnavailable(
    'YouTube did not offer a stream for this video. Try another video.',
  ),
  unavailable('YouTube did not offer a playable stream'),
  restricted('YouTube requires sign-in or permission for this video.'),
  verificationRequired('YouTube requires viewer verification.'),
  unknownAvailability('YouTube did not confirm this video’s availability.'),
  extractionFailed('The Windows media helper could not read this video.'),
  certificateFailed('Could not verify the media server’s certificate.'),
  protectedManifest('This playlist requires protected playback.'),
  manifestGone('The requested video playlist is no longer available.'),
  unplayable('YouTube declined playback in this app (UNPLAYABLE).'),
  serviceUnavailable('YouTube marked this video unavailable.'),
  noFormats('No supported audio and video tracks were provided.'),
  invalidPlayer('YouTube returned an invalid player response.'),
  invalidPlaylist('No supported HLS variant was provided.'),
  missingLive('This live stream has no available playlist.'),
  throttled('YouTube is rate limiting requests. Try again later.'),
  expired('Playback links expired. Retry to refresh them.'),
  qualityUnavailable(
    'Selected resolution unavailable. Choose Auto or another quality.',
  ),
  runtime(
    'Windows playback runtime is incomplete. Extract the entire release and try again.',
  ),
  timeout('YouTube took too long to respond'),
  network('Could not reach YouTube');

  const StreamFailure(this.message);
  final String message;

  bool get requiresYouTube =>
      this == verificationRequired || this == restricted;

  String duringRecovery(String? previous) =>
      requiresYouTube || this == throttled || this == protectedManifest
      ? message
      : previous ?? message;
}

class StreamResolver {
  static const _timeout = Duration(seconds: 20);
  final _searches = <(String, String?), Future<VideoPage>>{};

  Future<void> openWithFallback(
    VideoItem video,
    String quality,
    Future<void> Function(String, Duration) attempt,
  ) async {
    const regular = Duration(seconds: 30);
    if (quality != 'Auto' || !video.fromYouTube || video.isLive) {
      return attempt(quality, regular);
    }
    try {
      await attempt(quality, const Duration(seconds: 8));
    } on TimeoutException {
      await attempt('480p', regular);
    }
  }

  final Future<Map<String, dynamic>> Function(String, {int? maxHeight}) _stream;
  Map<String, dynamic>? _preview;
  final _previewAge = Stopwatch();
  final _desktopRequests = <(String, int?), Future<Map<String, dynamic>>>{};

  Future<Map<String, dynamic>> _desktopRequest(String id, {int? maxHeight}) {
    final key = (id, maxHeight);
    return _desktopRequests.putIfAbsent(key, () {
      late final Future<Map<String, dynamic>> request;
      request = _request(id, maxHeight: maxHeight).whenComplete(() {
        if (identical(_desktopRequests[key], request)) _desktopRequests.remove(key);
      });
      return request;
    });
  }

  StreamResolver({
    Future<Map<String, dynamic>> Function(String, {int? maxHeight})? stream,
  }) : _stream = stream ?? NativeCore.stream;

  void invalidate(VideoItem video) {
    if (!video.fromYouTube) return;
    _desktopRequests.removeWhere((key, _) => key.$1 == video.id);
    if (_preview?['id'] == video.id) _preview = null;
    NativeCore.invalidateStream(video.id);
  }

  Future<Map<String, dynamic>> _request(
    String id, {
    int? maxHeight,
    bool? windowsHls,
  }) async {
    try {
      if (windowsHls != null) {
        return await NativeCore.stream(
          id,
          maxHeight: maxHeight,
          windowsHls: windowsHls,
        ).timeout(_timeout);
      }
      return await _stream(id, maxHeight: maxHeight).timeout(_timeout);
    } on StateError catch (error) {
      final reason = error.message;
      if (isWindowsDesktop) {
        final failure = switch (reason) {
          'LOGIN_REQUIRED' => StreamFailure.restricted,
          'VERIFICATION_REQUIRED' => StreamFailure.verificationRequired,
          'MISSING_AVAILABILITY' ||
          'UNKNOWN_AVAILABILITY' => StreamFailure.unknownAvailability,
          'EXTRACTOR_FAILED' => StreamFailure.extractionFailed,
          'EXTRACTOR_OPTIONS' => StreamFailure.runtime,
          'CERTIFICATE_FAILED' => StreamFailure.certificateFailed,
          'PROTECTED_MANIFEST' => StreamFailure.protectedManifest,
          'MANIFEST_GONE' => StreamFailure.manifestGone,
          'UNPLAYABLE' => StreamFailure.unplayable,
          'UNAVAILABLE' => StreamFailure.serviceUnavailable,
          'NO_FORMAT' => StreamFailure.noFormats,
          'QUALITY_UNAVAILABLE' => StreamFailure.qualityUnavailable,
          'INVALID_RESPONSE' => StreamFailure.invalidPlayer,
          'INVALID_MANIFEST' || 'NO_VARIANT' => StreamFailure.invalidPlaylist,
          'NO_LIVE_MANIFEST' => StreamFailure.missingLive,
          'RATE_LIMITED' => StreamFailure.throttled,
          'EXPIRED' => StreamFailure.expired,
          _ => null,
        };
        if (failure != null) throw failure;
      }
      if (reason == 'LOGIN_REQUIRED') throw StreamFailure.anonymousUnavailable;
      if (reason == 'UNAVAILABLE') throw StreamFailure.unavailable;
      if (reason == 'TIMEOUT') throw StreamFailure.timeout;
      if (reason == 'NETWORK') throw StreamFailure.network;
      if (reason == 'RUNTIME') throw StreamFailure.runtime;
      if (reason == 'NO_FORMAT') throw StreamFailure.unavailable;
      if (reason == 'INVALID_RESPONSE') throw StreamFailure.network;
      if (reason.contains('missing HLS manifest') ||
          reason.contains('no HLS variant') ||
          reason.contains('UNPLAYABLE')) {
        throw StreamFailure.unavailable;
      }
      if (reason.contains('timed out')) throw StreamFailure.timeout;
      if (reason.contains('error sending request')) throw StreamFailure.network;
      rethrow;
    }
  }

  Future<Map<String, dynamic>> desktopSource(VideoItem video, String quality) async {
    if (!video.fromYouTube) return {'streamUrl': video.streamUrl};
    final height = video.isLive ? null : int.tryParse(quality.split('p').first);
    final Map<String, dynamic> source;
    try {
      source = await _desktopRequest(video.id, maxHeight: height);
    } on TimeoutException {
      throw StreamFailure.timeout;
    }
    if (height != null && source['quality'] != quality && source['isLive'] != true) {
      throw StreamFailure.qualityUnavailable;
    }
    return source;
  }

  Future<VideoPage> search(String query, String? cursor) async {
    final normalized = query.trim().replaceAll(RegExp(r'\s+'), ' ');
    final key = (normalized.toLowerCase(), cursor);
    final request = _searches.putIfAbsent(key, () => _search(normalized, cursor));
    try {
      return await request;
    } finally {
      if (identical(_searches[key], request)) _searches.remove(key);
    }
  }

  Future<VideoPage> _search(String query, String? cursor) async {
    final page = await NativeCore.search(
      query,
      cursor,
    ).timeout(_timeout);
    return (
      items: [
        for (final item in page['items'] as List)
          VideoItem.fromMap(Map<String, dynamic>.from(item as Map)),
      ],
      next: page['next'] as String?,
    );
  }

  Future<VideoItem?> parse(String input) async {
    final url = Uri.tryParse(input.trim());
    if (url != null &&
        url.scheme == 'https' &&
        url.host.isNotEmpty &&
        RegExp(
          r'\.(mp4|mkv|webm|mov|m3u8|mpd)$',
          caseSensitive: false,
        ).hasMatch(url.path)) {
      return VideoItem(
        id: url.toString(),
        title: url.pathSegments.last,
        channel: url.host,
        durationSec: 0,
        posterSeed: url.host,
        streamUrl: url.toString(),
      );
    }
    final id = youtubeVideoId(input);
    if (id == null) return null;
    try {
      final data = isWindowsDesktop ? await _desktopRequest(id) : await _request(id);
      final item = VideoItem.fromMap(data);
      if (isWindowsDesktop) return item;
      _preview = data;
      _previewAge
        ..reset()
        ..start();
      return item;
    } on StreamFailure {
      rethrow;
    } on TimeoutException {
      throw StreamFailure.timeout;
    } catch (_) {
      return null;
    }
  }

  Future<PlaybackSource> resolve(
    VideoItem video, {
    required String quality,
    bool automaticRetry = false,
    bool? windowsHls,
    Duration start = Duration.zero,
  }) async {
    if (!video.fromYouTube) {
      if (!video.isPlayable) throw StateError('Missing media URL');
      return PlaybackSource.fromResolved({
        'streamUrl': video.streamUrl,
      }, live: video.isLive);
    }
    final height = video.isLive ? null : int.tryParse(quality.split('p').first);
    final preview = _preview;
    _preview = null;
    final data =
        windowsHls == null &&
            preview != null &&
            preview['id'] == video.id &&
            quality == 'Auto' &&
            !video.isLive &&
            _previewAge.elapsed < const Duration(minutes: 1)
        ? preview
        : await _request(video.id, maxHeight: height, windowsHls: windowsHls);
    final selected = int.tryParse('${data['quality']}'.split('p').first);
    if (!automaticRetry &&
        height != null &&
        selected != null &&
        selected != height &&
        data['isLive'] != true) {
      throw StreamFailure.qualityUnavailable;
    }
    return PlaybackSource.fromResolved(data, live: video.isLive, start: start);
  }
}
