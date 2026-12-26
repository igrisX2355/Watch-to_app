import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../services/playback_source.dart';
import '../services/stream_resolver.dart';
import '../state/app_state.dart';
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
  bool _opening = false;
  bool? _lastPlaying;
  int _lastSeek = -1;
  int _lastPosition = -1;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    _state = state;
    if (state.activeRoom != widget.room || state.resolver == null) return;
    if (_revision != state.sourceRevision) {
      _revision = state.sourceRevision;
      unawaited(_load(_revision));
    } else {
      unawaited(_applyControls(_revision));
    }
  }

  void _created(int id) {
    _channel = MethodChannel('watchto/media3/$id');
    _events = EventChannel('watchto/media3/$id/events')
        .receiveBroadcastStream()
        .listen(_onEvent, onError: (_) => _fail('Media3 event channel failed'));
    if (_state != null && _revision == _state!.sourceRevision) {
      unawaited(_load(_revision));
    }
  }

  Future<void> _load(int revision) async {
    final state = _state;
    final channel = _channel;
    if (state == null || channel == null || _opening || !mounted) return;
    _opening = true;
    _ready = false;
    _source?.release();
    _source = null;
    try {
      final room = widget.room;
      final source = await state.resolver!.resolve(
        room.video,
        quality: room.quality,
      );
      if (!mounted || revision != state.sourceRevision) {
        source.release();
        return;
      }
      _source = source;
      state.setAvailableQualities(source.qualities);
      final maxHeight = int.tryParse(room.quality.split('p').first) ?? 0;
      await channel.invokeMethod<void>('load', {
        'dash': source.dash,
        'url': source.nativeUrl,
        'maxHeight': maxHeight,
      });
      _lastSeek = -1;
      _lastPlaying = null;
      _ready = true;
      await _applyControls(revision, initial: true);
    } on StreamFailure catch (error) {
      _fail(error.message);
    } on TimeoutException {
      _fail('Media3 playback timed out');
    } catch (_) {
      _fail('Could not open the media tracks');
    } finally {
      _opening = false;
      if (mounted && state.sourceRevision != revision) {
        _revision = state.sourceRevision;
        unawaited(_load(_revision));
      }
    }
  }

  Future<void> _applyControls(int revision, {bool initial = false}) async {
    final state = _state;
    final channel = _channel;
    if (!mounted ||
        !_ready ||
        state == null ||
        channel == null ||
        revision != state.sourceRevision) {
      return;
    }
    final room = widget.room;
    try {
      await channel.invokeMethod<void>('volume', room.volume);
      await channel.invokeMethod<void>('rate', room.rate);
      await channel.invokeMethod<void>('repeat', room.loopEnabled);
      if (_lastSeek != state.seekRevision && !room.video.isLive) {
        await channel.invokeMethod<void>('seek', room.positionSec * 1000);
        _lastSeek = state.seekRevision;
      }
      if (initial || _lastPlaying != room.playing) {
        _lastPlaying = room.playing;
        await channel.invokeMethod<void>(room.playing ? 'play' : 'pause');
      }
    } catch (_) {
      _fail('Player controls did not respond');
    }
  }

  void _onEvent(dynamic value) {
    if (!mounted || value is! Map || !_ready) return;
    final state = _state;
    if (state == null ||
        state.activeRoom != widget.room ||
        _revision != state.sourceRevision) {
      return;
    }
    final position = (value['positionMs'] as num?)?.toInt() ?? 0;
    final duration = (value['durationMs'] as num?)?.toInt() ?? 0;
    final buffered = (value['bufferedMs'] as num?)?.toInt() ?? 0;
    final buffering = value['buffering'] == true;
    if (value['error'] is String) {
      _fail('Media3 playback failed');
      return;
    }
    if (position ~/ 1000 != _lastPosition && _lastSeek == state.seekRevision) {
      _lastPosition = position ~/ 1000;
      state.reportPlayback(widget.room, position: _lastPosition);
    }
    if (duration > 0 && duration ~/ 1000 != widget.room.video.durationSec) {
      state.reportPlayback(widget.room, duration: duration ~/ 1000);
    }
    state.reportBuffer(
      widget.room,
      revision: _revision,
      buffered: Duration(milliseconds: buffered),
      buffering: buffering,
      percentage: duration > 0 ? (buffered * 100 / duration).clamp(0, 100) : 0,
    );
    if (value['completed'] == true) {
      state.completePlayback(
        widget.room,
        position: Duration(milliseconds: position),
      );
    }
  }

  void _fail(String message) {
    final state = _state;
    if (!mounted || state == null || state.activeRoom != widget.room) return;
    state.resolver?.invalidate(widget.room.video);
    _ready = false;
    _source?.release();
    _source = null;
    state.reportPlayback(widget.room, error: message);
    setState(() => _error = message);
  }

  @override
  void dispose() {
    _events?.cancel();
    _source?.release();
    _channel?.invokeMethod<void>('dispose').ignore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final error = state.playbackError ?? _error;
    return Stack(
      fit: StackFit.expand,
      children: [
        FluidSwitcher(
          child: PosterArt(
            key: ValueKey(widget.room.video.id),
            seed: widget.room.video.posterSeed,
            thumbnail: widget.room.video.thumbnail,
            radius: 0,
          ),
        ),
        if (defaultTargetPlatform == TargetPlatform.android)
          AndroidView(
            key: ValueKey('media3-${widget.room.id}'),
            viewType: 'watchto/media3_view',
            onPlatformViewCreated: _created,
            creationParams: const <String, Object?>{},
            creationParamsCodec: const StandardMessageCodec(),
          ),
        if (error != null)
          ColoredBox(
            color: const Color(0xc5080616),
            child: Center(
              child: Text(
                state.isHost ? '$error · Tap to retry' : error,
                style: const TextStyle(color: Colors.white, fontSize: 15),
                textAlign: TextAlign.center,
              ),
            ),
          )
        else if (!_ready || state.buffering)
          Center(
            child: CircularProgressIndicator(value: state.bufferingProgress),
          ),
      ],
    );
  }
}
