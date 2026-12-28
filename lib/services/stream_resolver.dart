import 'dart:async';

import 'package:flutter/services.dart' show PlatformException;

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
  runtime(
    'Windows playback runtime is incomplete. Extract the entire release and try again.',
  ),
  timeout('YouTube took too long to respond'),
  verification('YouTube requested verification for this video'),
  dns('Could not find YouTube on this network (DNS)'),
  tls('Could not establish a secure connection to YouTube'),
  restricted('This video is unavailable for playback'),
  parsing('Could not parse the YouTube video response'),
  extraction('Could not extract video streams from YouTube'),
  http('YouTube returned an HTTP error during stream acquisition'),
  acquisition('Stream acquisition failed (unclassified Android error)'),
  network('Could not reach YouTube');

  const StreamFailure(this.message);
  final String message;

  static StreamFailure fromAndroid(PlatformException error) {
    final details = error.details;
    final type = details is String
        ? details.split(':').first.split('.').last
        : '';
    return switch (type) {
      'SignInConfirmNotBotException' || 'ReCaptchaException' => verification,
      'UnknownHostException' => dns,
      'SocketTimeoutException' || 'TimeoutException' => timeout,
      'SSLHandshakeException' ||
      'SSLException' ||
      'SSLPeerUnverifiedException' => tls,
      'ConnectException' ||
      'SocketException' ||
      'NoRouteToHostException' => network,
      'ContentNotAvailableException' ||
      'AgeRestrictedContentException' ||
      'PrivateContentException' ||
      'GeographicRestrictionException' ||
      'PaidContentException' ||
      'UnsupportedContentInCountryException' => restricted,
      'ParsingException' => parsing,
      'ExtractionException' => extraction,
      'HttpResponseException' => http,
      'IllegalStateException'
          when error.message?.startsWith('No playable stream') == true =>
        unavailable,
      _ => acquisition,
    };
  }
}

class StreamResolver {
  static const _timeout = Duration(seconds: 20);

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

  StreamResolver({
    Future<Map<String, dynamic>> Function(String, {int? maxHeight})? stream,
  }) : _stream = stream ?? NativeCore.stream;

  void invalidate(VideoItem video) {
    if (!video.fromYouTube) return;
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
    } on PlatformException catch (error) {
      if (error.code != 'stream_error') rethrow;
      throw StreamFailure.fromAndroid(error);
    } on StateError catch (error) {
      final reason = error.message;
      if (reason == 'LOGIN_REQUIRED') throw StreamFailure.anonymousUnavailable;
      if (reason == 'UNAVAILABLE') throw StreamFailure.unavailable;
      if (reason == 'TIMEOUT') throw StreamFailure.timeout;
      if (reason == 'NETWORK') throw StreamFailure.network;
      if (reason == 'RUNTIME') throw StreamFailure.runtime;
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

  Future<VideoPage> search(String query, String? cursor) async {
    final page = await NativeCore.search(
      query.trim(),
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
      final data = await _request(id);
      final item = VideoItem.fromMap(data);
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
    bool? windowsHls,
  }) async {
    if (!video.fromYouTube) {
      if (!video.isPlayable) throw StateError('Missing media URL');
      return PlaybackSource.fromResolved({
        'streamUrl': video.streamUrl,
      }, live: video.isLive);
    }
    final height = int.tryParse(quality.split('p').first);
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
    return PlaybackSource.fromResolved(data, live: video.isLive);
  }
}
