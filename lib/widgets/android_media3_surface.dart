import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../services/playback_source.dart';
import '../services/stream_resolver.dart';
import '../state/app_state.dart';
import '../state/room_updates.dart';
import 'fluid_switcher.dart';
import 'misc.dart';

class AndroidMedia3Surface extends StatefulWidget {
  const AndroidMedia3Surface({
    super.key,
    required this.room,
    required this.fit,
  });

  final Room room;
  final BoxFit fit;

  @override
  State<AndroidMedia3Surface> createState() => _AndroidMedia3SurfaceState();
}

class _AndroidMedia3SurfaceState extends State<AndroidMedia3Surface> {
  AppState? _state;
  MethodChannel? _channel;
  StreamSubscription<dynamic>? _events;
  int _revision = -1;
  PlaybackSource? _source;
  bool _ready = false;
  static const _service = MethodChannel('watchto/player');
  int? _texture;
  int? _fallbackPosition;
  int _quarterTurns = 0;
  bool _opening = false, _platformView = false;
  double _aspect = 16 / 9;
  bool _serviceActive = false;
  Future<void> _controls = Future.value();
  ({double volume, double rate, bool repeat})? _settings;
  bool? _lastPlaying;
  int _lastSeek = -1;
  int _lastPosition = -1;
  int? _recoveredRevision;
  int _healthySeconds = 0;
  bool _current(int revision) =>
      mounted &&
      _state?.activeRoom == widget.room &&
      revision == _revision &&
      _state?.sourceRevision == revision &&
      _state?.playbackError == null;

  void _backgroundAudio(bool active) {
    if (active == _serviceActive) return;
    _serviceActive = active;
    _service.invokeMethod<void>('playback', active).ignore();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = RoomUpdates.watch(context, RoomPart.surface);
    _state = state;
    if (state.activeRoom != widget.room || state.resolver == null) return;
    if (!_opening &&
        !_platformView &&
        _channel == null &&
        defaultTargetPlatform == TargetPlatform.android) {
      _opening = true;
      unawaited(_openOutput());
    }
    if (_revision != state.sourceRevision) {
      _fallbackPosition = null;
      _revision = state.sourceRevision;
      unawaited(_load(_revision));
    } else if (_ready) {
      unawaited(_applyControls(_revision));
    }
  }

  @override
  void didUpdateWidget(AndroidMedia3Surface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fit != widget.fit) _updateFit();
  }

  void _updateFit() {
    if (_texture != null) return;
    _channel?.invokeMethod<void>('cover', widget.fit == BoxFit.cover).ignore();
  }

  Future<void> _openOutput() async {
    int? id;
    try {
      id = await _service.invokeMethod<int>('createTexture');
    } on MissingPluginException {
      id = null;
    } on PlatformException {
      id = null;
    }
    _opening = false;
    if (!mounted ||
        _state?.activeRoom != widget.room ||
        _state?.resolver == null) {
      if (id != null) {
        MethodChannel('watchto/media3/texture-$id')
            .invokeMethod<void>('dispose')
            .ignore();
      }
      return;
    }
    setState(() {
      _texture = id;
      _platformView = id == null;
    });
    if (id != null) _created('texture-$id');
  }

  bool _retryPlatform(String reason, {int? positionMs}) {
    if (_texture == null || !reason.startsWith('ERROR_CODE_DECOD')) {
      return false;
    }
    if (_state?.remote == false) {
      _fallbackPosition = positionMs != null && positionMs > 0
          ? positionMs
          : widget.room.positionMs;
    }
    _events?.cancel();
    _events = null;
    _channel?.invokeMethod<void>('dispose').ignore();
    _channel = null;
    _controls = Future.value();
    _backgroundAudio(false);
    setState(() {
      _texture = null;
      _platformView = true;
      _ready = false;
    });
    return true;
  }

  void _created(Object id) {
    if (!mounted) return;
    final channel = _channel = MethodChannel('watchto/media3/$id');
    _updateFit();
    _events = EventChannel('watchto/media3/$id/events')
        .receiveBroadcastStream()
        .listen(
          (event) {
            if (identical(channel, _channel)) _onEvent(event);
          },
          onError: (_) {
            if (identical(channel, _channel)) {
              _fail(_revision, 'Media3 event channel failed');
            }
          },
        );
    if (_state != null && _revision == _state!.sourceRevision) {
      final resume = _fallbackPosition;
      _fallbackPosition = null;
      unawaited(_load(_revision, resumeMs: resume));
    }
  }

  Future<void> _load(int revision, {int? resumeMs}) async {
    final state = _state;
    final channel = _channel;
    if (state == null || channel == null || !_current(revision)) return;
    bool current() => identical(channel, _channel) && _current(revision);
    _ready = false;
    _backgroundAudio(false);
    _source?.release();
    _source = null;
    var stage = 'Stream acquisition';
    try {
      await channel.invokeMethod<void>('stop');
      if (!current()) return;
      final room = widget.room;
      final maxHeight = int.tryParse(room.quality.split('p').first) ?? 0;
      final source = await state.resolver!.resolve(
        room.video,
        quality: room.quality,
      );
      if (!current()) {
        source.release();
        return;
      }
      _source = source;
      state.setAvailableQualities(source.qualities);
      stage = 'Media3';
      final startMs = room.video.isLive
          ? null
          : resumeMs != null && _lastSeek == state.seekRevision
          ? resumeMs
          : state.remote
          ? state.roomStartMs(room)
          : null;
      final resumeSeek = startMs == null ? null : state.seekRevision;
      await channel
          .invokeMethod<void>('load', {
            'revision': revision,
            if (startMs != null) 'startMs': startMs,
            'dash': source.dash,
            'live': room.video.isLive,
            'url': source.nativeUrl,
            'audio': source.nativeAudioUrl,
            'maxHeight': maxHeight,
          })
          .timeout(const Duration(seconds: 32));
      if (!current()) return;
      _lastSeek = resumeSeek ?? -1;
      _settings = null;
      _lastPlaying = null;
      _lastPosition = -1;
      setState(() => _ready = true);
      await _applyControls(revision, initial: true);
    } on StreamFailure catch (error) {
      if (current()) _fail(revision, error.message);
    } on TimeoutException {
      if (current()) _fail(revision, '$stage timed out');
    } on PlatformException catch (error) {
      if (!current()) return;
      final detail = error.code == 'media3' ? error.message : error.code;
      if (_retryPlatform(detail ?? '', positionMs: resumeMs)) return;
      _fail(revision, '$stage failed: $detail');
    } catch (error) {
      if (current()) _fail(revision, '$stage failed (${error.runtimeType})');
    }
  }

  Future<void> _applyControls(int revision, {bool initial = false}) {
    final channel = _channel;
    return _controls = _controls.then((_) {
      if (identical(channel, _channel)) return _sync(revision, initial);
    });
  }

  Future<void> _sync(int revision, bool initial) async {
    final state = _state;
    final channel = _channel;
    if (!_current(revision) ||
        !_ready ||
        state == null ||
        channel == null ||
        revision != state.sourceRevision) {
      return;
    }
    final room = widget.room;
    bool current() =>
        identical(channel, _channel) && _current(revision) && _ready;
    try {
      final settings = (
        volume: state.media.duckVideo ? room.volume * .35 : room.volume,
        rate: room.effectiveRate,
        repeat: room.loopEnabled,
      );
      if (_settings?.volume != settings.volume) {
        await channel.invokeMethod<void>('volume', settings.volume);
        if (!current()) return;
      }
      if (_settings?.rate != settings.rate) {
        await channel.invokeMethod<void>('rate', settings.rate);
        if (!current()) return;
      }
      if (_settings?.repeat != settings.repeat) {
        await channel.invokeMethod<void>('repeat', settings.repeat);
        if (!current()) return;
      }
      _settings = settings;
      if (_lastSeek != state.seekRevision && !room.video.isLive) {
        final seek = state.seekRevision;
        await channel.invokeMethod<void>('seek', room.positionMs);
        if (!current()) return;
        _lastSeek = seek;
      } else if (room.video.isLive) {
        _lastSeek = state.seekRevision;
      }
      if (initial || _lastPlaying != room.shouldPlay) {
        _lastPlaying = room.shouldPlay;
        await channel.invokeMethod<void>(room.shouldPlay ? 'play' : 'pause');
      }
    } catch (_) {
      if (current()) _fail(revision, 'Player controls did not respond');
    }
  }

  void _onEvent(dynamic value) {
    if (value is! Map ||
        value['revision'] != _revision ||
        !_current(_revision)) {
      return;
    }
    if (!_ready) return;
    final state = _state!;
    final eventError = value['error'];
    if (eventError is String && eventError.isNotEmpty) {
      final position = (value['positionMs'] as num?)?.toInt();
      if (_retryPlatform(eventError, positionMs: position)) return;
      if (_recoverSegment(value['httpStatus'], position)) return;
      _fail(_revision, 'Media3: $eventError');
      return;
    }
    final width = value['width'];
    final height = value['height'];
    if (_texture != null) {
      final aspect =
          (value['aspect'] as num?)?.toDouble() ??
          (width is int && height is int && height > 0
              ? width / height
              : _aspect);
      final rotation = value['rotation'];
      final turns = switch (rotation) {
        90 => 1,
        180 => 2,
        270 => 3,
        _ => 0,
      };
      if (aspect.isFinite &&
          aspect > 0 &&
          (aspect != _aspect || turns != _quarterTurns)) {
        setState(() {
          _aspect = aspect;
          _quarterTurns = turns;
        });
      }
    }
    if (width is int && height is int && width > 0 && height > 0) {
      state.videoStats = (
        width: width,
        height: height,
        dropped: value['droppedFrames'] as int? ?? 0,
      );
    }
    _backgroundAudio(
      value['playing'] == true ||
          (_serviceActive && value['buffering'] == true && widget.room.playing),
    );
    final position = (value['positionMs'] as num?)?.toInt() ?? 0;
    final duration = (value['durationMs'] as num?)?.toInt() ?? 0;
    final buffered = (value['bufferedMs'] as num?)?.toInt() ?? 0;
    final buffering = value['buffering'] == true;
    if (position ~/ 1000 != _lastPosition && _lastSeek == state.seekRevision) {
      if (_recoveredRevision == _revision && value['playing'] == true) {
        final delta = position ~/ 1000 - _lastPosition;
        if (_lastPosition >= 0 && delta > 0 && delta <= 3) {
          _healthySeconds += delta;
          if (_healthySeconds >= 30) _recoveredRevision = null;
        }
      }
      _lastPosition = position ~/ 1000;
    }
    if (_lastSeek == state.seekRevision) {
      state.reportPosition(
        widget.room,
        position,
        advancing: value['playing'] == true,
      );
    }
    if (duration > 0 && duration ~/ 1000 != widget.room.video.durationSec) {
      state.reportPlayback(widget.room, duration: duration ~/ 1000);
    }
    state.reportBuffer(
      widget.room,
      revision: _revision,
      buffered: Duration(milliseconds: buffered),
      buffering: buffering,
      percentage: ((buffered - position) / 100).clamp(0, 100),
    );
    if (value['completed'] == true) {
      state.completePlayback(
        widget.room,
        position: Duration(milliseconds: position),
      );
    }
  }

  bool _recoverSegment(Object? status, int? positionMs) {
    final room = widget.room;
    final revision = _revision;
    if (_recoveredRevision == revision || room.video.isLive) return false;
    final expired =
        room.video.fromYouTube &&
        (positionMs ?? 0) > 0 &&
        const {0, 403, 404, 410}.contains(status);
    if (!expired && !const {408, 500, 502, 503, 504}.contains(status)) {
      return false;
    }
    _recoveredRevision = revision;
    _healthySeconds = 0;
    setState(() => _ready = false);
    final state = _state!;
    final resumeMs = positionMs != null && positionMs > 0
        ? positionMs
        : room.positionMs;
    state.reportBuffer(
      room,
      revision: revision,
      buffered: Duration(milliseconds: resumeMs),
      buffering: true,
      percentage: 0,
    );
    state.resolver?.invalidate(room.video);
    unawaited(
      Future<void>.delayed(const Duration(seconds: 1), () {
        if (_current(revision)) return _load(revision, resumeMs: resumeMs);
      }),
    );
    return true;
  }

  void _fail(int revision, String message) {
    final state = _state;
    if (state == null || !_current(revision)) return;
    _backgroundAudio(false);
    _channel?.invokeMethod<void>('stop').ignore();
    state.resolver?.invalidate(widget.room.video);
    _ready = false;
    _source?.release();
    _source = null;
    state.reportPlayback(widget.room, error: message);
  }

  @override
  void dispose() {
    _backgroundAudio(false);
    _events?.cancel();
    _source?.release();
    _channel?.invokeMethod<void>('dispose').ignore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = RoomUpdates.watch(context, RoomPart.surface);
    final error = state.playbackError;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!_ready)
          FluidSwitcher(
            child: PosterArt(
              key: ValueKey(widget.room.video.id),
              seed: widget.room.video.posterSeed,
              thumbnail: widget.room.video.thumbnail,
              radius: 0,
            ),
          ),
        if (_texture case final id?)
          ColoredBox(
            color: Colors.black,
            child: FittedBox(
              fit: widget.fit,
              clipBehavior: Clip.hardEdge,
              child: SizedBox(
                width: 1080 * _aspect,
                height: 1080,
                child: RotatedBox(
                  quarterTurns: _quarterTurns,
                  child: Texture(
                    textureId: id,
                    filterQuality: FilterQuality.low,
                  ),
                ),
              ),
            ),
          )
        else if (_platformView &&
            state.resolver != null &&
            defaultTargetPlatform == TargetPlatform.android)
          PlatformViewLink(
            key: const ValueKey('media3'),
            viewType: 'watchto/media3_view',
            surfaceFactory: (context, controller) => AndroidViewSurface(
              controller: controller as AndroidViewController,
              hitTestBehavior: PlatformViewHitTestBehavior.transparent,
              gestureRecognizers: const {},
            ),
            onCreatePlatformView: (params) =>
                PlatformViewsService.initSurfaceAndroidView(
                    id: params.id,
                    viewType: params.viewType,
                    layoutDirection: Directionality.of(context),
                  )
                  ..addOnPlatformViewCreatedListener(
                    params.onPlatformViewCreated,
                  )
                  ..addOnPlatformViewCreatedListener(_created)
                  ..create(),
          ),
        if (error != null)
          ColoredBox(
            color: const Color(0xc5080616),
            child: Center(
              child: Text(
                '$error · Tap to retry',
                style: const TextStyle(color: Colors.white, fontSize: 15),
                textAlign: TextAlign.center,
              ),
            ),
          )
        else if (state.resolver != null && (!_ready || state.buffering))
          Center(
            child: CircularProgressIndicator(value: state.bufferingProgress),
          ),
      ],
    );
  }
}
