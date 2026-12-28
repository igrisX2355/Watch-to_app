import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../models/models.dart';
import '../services/playback_source.dart';
import '../services/native_stub.dart' if (dart.library.ffi) '../services/native_core.dart';
import '../services/room_player.dart';
import '../services/stream_resolver.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import 'fluid_switcher.dart';
import 'misc.dart';
import 'android_media3_surface.dart';
import 'desktop_surface.dart';

class RoomVideoSurface extends StatefulWidget {
  const RoomVideoSurface({
    super.key,
    required this.room,
    this.fit = BoxFit.contain,
  });
  final BoxFit fit;
  final Room room;

  @override
  State<RoomVideoSurface> createState() => _RoomVideoSurfaceState();
}

class _RoomVideoSurfaceState extends State<RoomVideoSurface> {
  @override
  Widget build(BuildContext context) =>
      defaultTargetPlatform == TargetPlatform.android
      ? AndroidMedia3Surface(room: widget.room, fit: widget.fit)
      : defaultTargetPlatform == TargetPlatform.windows
      ? DesktopSurface(room: widget.room, fit: widget.fit)
      : _MpvSurface(room: widget.room, fit: widget.fit);
}

class _MpvSurface extends StatefulWidget {
  const _MpvSurface({required this.room, required this.fit});
  final Room room;
  final BoxFit fit;

  @override
  State<_MpvSurface> createState() => _MpvRoomState();
}

class _MpvRoomState extends State<_MpvSurface> with WidgetsBindingObserver {
  late AppState _state;
  Player? _player;
  VideoController? _controller;
  Future<void>? _initialization;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  int _source = -1;
  int _seek = -1;
  bool _ready = false;
  PlaybackSource? _activeSource;
  bool _requestedPlay = false;
  bool _started = false;
  int? _lowSinceMs;
  Future<void> _controlQueue = Future<void>.value();
  int? _recoveryRevision;
  int? _deliveryRetry;
  int _lastSyncCheck = -1;
  int? _driftStart;
  bool _checkingSync = false;
  Timer? _errorCheck;

  bool _current(int revision) =>
      mounted &&
      _state.activeRoom == widget.room &&
      _source == revision &&
      _state.sourceRevision == revision &&
      _state.playbackError == null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _acceptEvents) {
      unawaited(_applyControls(_source));
    }
  }

  bool get _acceptEvents => _ready && _current(_source);

  Future<void> _checkSync(Player player, int seconds) async {
    final native = player.platform;
    if (_checkingSync || (native is! NativePlayer && native is! RoomPlayer) || seconds == _lastSyncCheck) {
      return;
    }
    final revision = _source;
    final seek = _seek;
    final room = widget.room;
    if (seconds < _lastSyncCheck || seconds - _lastSyncCheck > 3) {
      _driftStart = null;
    }
    _lastSyncCheck = seconds;
    if (!room.playing ||
        room.video.isLive ||
        player.state.buffering ||
        room.video.durationSec - seconds < 3 ||
        player.state.audioParams.sampleRate == null) {
      _driftStart = null;
      return;
    }
    _checkingSync = true;
    try {
      final offset = native is RoomPlayer ? native.avsync : double.tryParse(await (native as NativePlayer).getProperty('avsync'));
      if (!_ready || !_current(revision) || seek != _state.seekRevision) return;
      if (offset == null || !offset.isFinite || offset.abs() < 1) {
        _driftStart = null;
        return;
      }
      _driftStart ??= seconds;
      if (seconds - _driftStart! < 5) return;
      _driftStart = null;
      if (_recoveryRevision == revision) {
        _fail(revision, 'Video lost sync with audio');
        return;
      }
      _recoveryRevision = revision;
      setState(() => _ready = false);
      _activeSource?.release();
      _activeSource = null;
      await _load(revision);
    } finally {
      _checkingSync = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _state = AppScope.of(context);
    if (_state.resolver == null || _state.activeRoom != widget.room) return;
    if (_source != _state.sourceRevision) {
      _source = _state.sourceRevision;
      _driftStart = null;
      _ready = false;
      _activeSource?.release();
      _activeSource = null;
      unawaited(_load(_source));
    } else if (_acceptEvents) {
      unawaited(_applyControls(_source));
    }
  }

  int _ownerGeneration = 0;
  Future<void> _initialize() async {
    final generation = ++_ownerGeneration;
    final owner = await NativeCore.roomPlayer();
    if (!mounted || generation != _ownerGeneration) {
      await owner?.dispose();
      return;
    }
    if (owner == null) MediaKit.ensureInitialized();
    final player = Player(
      platformPlayer: owner,
      configuration: const PlayerConfiguration(title: 'Watchto'),
    );
    _player = player;
    final controller = owner != null ? null : VideoController(
      player,
      configuration: const VideoControllerConfiguration(hwdec: 'auto-safe'),
    );
    _controller = controller;
    _subscriptions.addAll([
      player.stream.position.listen((position) {
        if (!_acceptEvents || _seek != _state.seekRevision) return;
        final advanced = position.inSeconds != widget.room.positionSec;
        _state.reportPosition(widget.room, position.inMilliseconds,
            advancing: player.state.playing && !player.state.buffering);
        if (advanced) {
          if (!_started && player.state.playing && !player.state.buffering) {
            _started = true;
            unawaited(_applyControls(_source));
          }
          unawaited(_checkSync(player, position.inSeconds));
        }
      }),
      player.stream.duration.listen(_reportDuration),
      player.stream.playing.listen((playing) {
        if (!_acceptEvents ||
            _seek != _state.seekRevision ||
            player.state.completed ||
            player.state.playing != playing) {
          return;
        }
        if (!widget.room.scheduled && widget.room.playing == _requestedPlay &&
            playing != _requestedPlay) {
          _requestedPlay = playing;
          _state.reportPlayback(widget.room, playing: playing);
        }
      }),
      player.stream.buffering.listen((_) => _reportBuffer(player)),
      player.stream.buffer.listen((_) => _reportBuffer(player)),
      player.stream.bufferingPercentage.listen((_) => _reportBuffer(player)),
      player.stream.completed.listen((completed) {
        if (_acceptEvents && _seek == _state.seekRevision && completed) {
          final early =
              player.state.position.inSeconds + 2 <
              widget.room.video.durationSec;
          if (early && _refreshDelivery(_source)) return;
          _state.completePlayback(
            widget.room,
            position: player.state.position,
            deliveryError:
                _activeSource?.deliveryFailure ??
                PlaybackSource.takeError(player),
          );
          if (_state.playbackError != null) {
            _state.resolver?.invalidate(widget.room.video);
          }
        }
      }),
      player.stream.error.listen((message) {
        final source = _activeSource;
        final revision = _source;
        if (!_acceptEvents || source == null || message.isEmpty) return;
        _errorCheck ??= Timer(const Duration(milliseconds: 350), () async {
          _errorCheck = null;
          if (!_acceptEvents || !identical(source, _activeSource)) return;
          if (await source.stoppedAfterError(player) &&
              !player.state.completed &&
              identical(source, _activeSource)) {
            if (_refreshDelivery(revision)) return;
            _fail(
              revision,
              source.deliveryFailure ?? PlaybackSource.mpvError(message),
            );
          }
        });
      }),
      player.stream.log.listen((entry) {
        if (entry.level != 'error' && entry.level != 'fatal') return;
        final prefix = RegExp(r'^[a-zA-Z0-9_/-]{1,32}$').hasMatch(entry.prefix)
            ? entry.prefix
            : 'player';
        debugPrint(
          'libmpv $prefix ${entry.level}: ${PlaybackSource.mpvError(entry.text)}',
        );
      }),
    ]);
    if (controller == null) {
      setState(() {});
      return;
    }
    await controller.platform.future;
    if (mounted && identical(_player, player)) {
      await PlaybackSource.initialize(player);
    }
  }

  void _reportBuffer(Player player) {
    if (!_acceptEvents || _seek != _state.seekRevision) return;
    final room = widget.room;
    final native = player.platform;
    if (native is RoomPlayer && native.dimensions.value.width > 0) {
      final size = native.dimensions.value;
      _state.videoStats = (
        width: size.width,
        height: size.height,
        fps: native.sourceFps,
        dropped: native.droppedFrames,
        rendered: -1,
        codec: null,
      );
    }
    if (_started && !room.video.isLive && room.quality != 'Auto' &&
        _activeSource?.highFrameRate == true) {
      final position = player.state.position.inMilliseconds;
      final low = 5000 * room.effectiveRate;
      if (!room.shouldPlay || player.state.buffer.inMilliseconds - position > low ||
          room.video.durationSec * 1000 - position <= low || position < (_lowSinceMs ?? 0)) {
        _lowSinceMs = null;
      } else {
        _lowSinceMs ??= position;
        if (position - _lowSinceMs! >= 3000 * room.effectiveRate) {
          _state.suggestAuto(room, _source);
        }
      }
    }
    _state.reportBuffer(
      widget.room,
      revision: _source,
      buffered: player.state.buffer,
      buffering: player.state.buffering,
      percentage: player.state.bufferingPercentage,
    );
  }

  void _reportDuration(Duration duration) {
    if (!_acceptEvents || duration.inSeconds <= 0) return;
    if (duration.inSeconds != widget.room.video.durationSec) {
      _state.reportPlayback(widget.room, duration: duration.inSeconds);
    }
  }

  bool _refreshDelivery(int revision) {
    final source = _activeSource;
    if (!_current(revision) ||
        _deliveryRetry == revision ||
        source == null ||
        source.denied ||
        (!source.localMaster && !source.canRefreshDelivery) ||
        !widget.room.video.fromYouTube ||
        widget.room.video.isLive) {
      return false;
    }
    _deliveryRetry = revision;
    setState(() => _ready = false);
    _state.resolver?.invalidate(widget.room.video);
    source.release();
    _activeSource = null;
    unawaited(
      _load(
        revision,
        windowsHls: !source.localMaster,
        originalFailure: source.deliveryFailure,
      ),
    );
    return true;
  }

  Future<void> _load(
    int revision, {
    bool? windowsHls,
    String? originalFailure,
  }) async {
    _errorCheck?.cancel();
    _errorCheck = null;
    _started = false;
    _lowSinceMs = null;
    final room = widget.room;
    final video = room.video;
    final quality = room.quality;
    var initializing = true;
    var failure = 'Player initialization failed';
    try {
      await (_initialization ??= _initialize().timeout(
        const Duration(seconds: 12),
      ));
      if (!_current(revision)) return;
      initializing = false;
      failure = 'Player setup failed';
      final player = _player!;
      if (player.state.playing) {
        await player.pause().timeout(const Duration(seconds: 5));
      }
      if (!_current(revision)) return;
      final native = player.platform;
      final resolver = _state.resolver!;
      await resolver.openWithFallback(video, quality, (choice, timeout) async {
        if (!_current(revision)) return;
        if (choice != quality && _activeSource != null) {
          _activeSource?.release();
          _activeSource = null;
          await player.stop().timeout(const Duration(seconds: 5));
          if (!_current(revision)) return;
        }
        failure = 'Stream acquisition failed';
        final source = await resolver.resolve(
          video,
          quality: choice,
          automaticRetry: quality == 'Auto' && choice != quality,
          windowsHls: windowsHls,
          start: video.isLive ? Duration.zero : Duration(milliseconds: room.positionMs),
        );
        if (!_current(revision)) {
          source.release();
          return;
        }
        _state.setAvailableQualities(source.qualities);
        _activeSource = source;
        failure = 'Playback transport or decoder failed';
        if (native is RoomPlayer && _recoveryRevision != null) {
          final recovery = source.highFrameRate ? 'auto-copy' : 'no';
          await native.configure({'hwdec': _recoveryRevision == revision ? recovery : 'auto-safe'});
          if (!_current(revision)) return;
          if (_recoveryRevision != revision) _recoveryRevision = null;
        } else if (native is NativePlayer && _recoveryRevision != null) {
          final recovery = source.highFrameRate ? 'auto-copy' : 'no';
          await native.setProperty(
            'hwdec',
            _recoveryRevision == revision ? recovery : 'auto-safe',
          );
          if (!_current(revision)) return;
          if (_recoveryRevision != revision) _recoveryRevision = null;
        }
        final start = room.positionMs > 0 && !video.isLive && (source.isHls || native is RoomPlayer)
            ? Duration(milliseconds: room.positionMs)
            : null;
        _seek = start == null && room.positionMs > 0
            ? -1
            : _state.seekRevision;
        await source.open(
          player,
          live: video.isLive,
          rate: room.effectiveRate,
          current: () => _current(revision),
          start: start,
          timeout: timeout,
        );
      });
      if (!_current(revision)) return;
      await _applyControls(revision, initial: true);
      if (!_current(revision)) return;
      setState(() => _ready = true);
      _reportDuration(player.state.duration);
      _reportBuffer(player);
      await _applyControls(revision);
    } on StreamFailure catch (error) {
      _fail(
        revision,
        error.duringRecovery(originalFailure),
        streamFailure: error,
      );
    } on PlaybackFailure catch (error) {
      if (_refreshDelivery(revision)) return;
      _fail(revision, error.message);
    } on TimeoutException catch (error) {
      if (!_current(revision)) return;
      if (_refreshDelivery(revision)) return;
      if (initializing) _releasePlayer();
      _fail(
        revision,
        _activeSource?.deliveryFailure ?? error.message ?? '$failure (timeout)',
      );
    } catch (error) {
      if (!_current(revision)) return;
      if (initializing) _releasePlayer();
      final detail = error.runtimeType.toString();
      _fail(revision, _activeSource?.deliveryFailure ?? '$failure ($detail)');
    }
  }

  Future<void> _applyControls(int revision, {bool initial = false}) async {
    final operation = _controlQueue.then((_) async {
      if (!_current(revision)) return;
      final player = _player!;
      final room = widget.room;
      final mode = room.loopEnabled ? PlaylistMode.single : PlaylistMode.none;
      final targetSeek = _state.seekRevision;
      final seek = _seek != targetSeek;
      final targetPosition = Duration(milliseconds: room.positionMs);
      try {
        if (player.state.volume != room.volume * 100) {
          await player.setVolume(room.volume * 100);
        }
        final targetRate = room.effectiveRate;
        await _activeSource?.configureBuffer(player, live: room.video.isLive,
            rate: targetRate, starting: !_started, current: () => _current(revision));
        if (!_current(revision)) return;
        if (player.state.rate != targetRate) await player.setRate(targetRate);
        if (!_current(revision)) return;
        if (player.state.playlistMode != mode) {
          await player.setPlaylistMode(mode);
        }
        if (!_current(revision) || targetSeek != _state.seekRevision) return;
        if (room.scheduled && _requestedPlay) {
          _requestedPlay = false;
          await player.pause();
          if (!_current(revision) || targetSeek != _state.seekRevision) return;
        }
        if (seek && !room.video.isLive) {
          _lowSinceMs = null;
          _driftStart = null;
          await _activeSource!.seek(player, targetPosition);
          if (!_current(revision) || targetSeek != _state.seekRevision) return;
        }
        if (initial || _requestedPlay != room.shouldPlay) {
          _requestedPlay = room.shouldPlay;
          if (_requestedPlay) {
            await player.play();
          } else {
            await player.pause();
          }
        }
        if (_current(revision)) _seek = targetSeek;
      } catch (_) {
        _fail(revision, 'Player controls did not respond');
      }
    });
    _controlQueue = operation;
    try {
      await operation.timeout(const Duration(seconds: 12));
    } on TimeoutException {
      if (_current(revision)) {
        _controlQueue = Future<void>.value();
        _fail(revision, 'Player controls timed out');
      }
    }
  }

  void _fail(int revision, String message, {StreamFailure? streamFailure}) {
    if (!_current(revision)) return;
    _state.resolver?.invalidate(widget.room.video);
    _ready = false;
    _activeSource?.release();
    _activeSource = null;
    _state.reportPlayback(
      widget.room,
      error: message,
      streamFailure: streamFailure,
    );
    unawaited(_player?.stop());
  }

  void _releasePlayer() {
    _ownerGeneration++;
    _errorCheck?.cancel();
    _errorCheck = null;
    _initialization = null;
    _controller = null;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    final player = _player;
    _player = null;
    if (player != null) PlaybackSource.dispose(player).ignore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ready = false;
    _activeSource?.release();
    _releasePlayer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = widget.room.video;
    final controller = _controller;
    final owner = _player?.platform;
    final error = _state.playbackError;
    return Stack(
      fit: StackFit.expand,
      children: [
        FluidSwitcher(
          child: PosterArt(
            key: ValueKey(video.id),
            seed: video.posterSeed,
            thumbnail: video.thumbnail,
            radius: 0,
          ),
        ),
        if (owner is RoomPlayer)
          ValueListenableBuilder(
            valueListenable: owner.dimensions,
            builder: (context, size, child) => size.width == 0 || size.height == 0
                ? const SizedBox.shrink()
                : ClipRect(child: FittedBox(fit: widget.fit, child: SizedBox(width: size.width.toDouble(), height: size.height.toDouble(), child: child))),
            child: Texture(textureId: owner.texture),
          )
        else if (controller != null)
          Video(
            controller: controller,
            pauseUponEnteringBackgroundMode: false,
            controls: NoVideoControls,
            fit: widget.fit,
          ),
        if (error != null)
          ColoredBox(
            color: const Color(0xc5080616),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(Spacing.s4),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _state.youtubeHandoffId != null
                        ? '$error\nTap to open YouTube in your browser. Browser playback won’t sync with the room.'
                        : '$error · Tap to retry',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          )
        else if (_state.resolver != null && (!_ready || _state.buffering))
          Center(
            child: SizedBox.square(
              dimension: 72,
              child: CircularProgressIndicator(
                value: _state.bufferingProgress,
                semanticsLabel: 'Buffering',
                strokeWidth: 2,
                valueColor: const AlwaysStoppedAnimation(Color(0xffd8c4ff)),
              ),
            ),
          ),
      ],
    );
  }
}
