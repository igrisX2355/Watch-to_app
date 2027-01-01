import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../models/models.dart';
import '../services/desktop_player.dart';
import '../services/diagnostics.dart';
import '../services/stream_resolver.dart';
import '../state/app_state.dart';
import '../state/room_updates.dart';

class DesktopSurface extends StatefulWidget {
  const DesktopSurface({
    super.key,
    required this.room,
    required this.fit,
    this.create,
  });
  final Room room;
  final BoxFit fit;
  final DesktopPlayer Function(String mode)? create;

  @override
  State<DesktopSurface> createState() => _DesktopSurfaceState();
}

class _DesktopSurfaceState extends State<DesktopSurface> {
  late AppState state;
  DesktopPlayer? player;
  DesktopControl? sent;
  int source = -1;
  bool visible = false;
  Timer? timer;
  bool ended = false;
  bool recovered = false;
  final frameWait = Stopwatch();
  int acquired = 0;
  int decoded = 0;
  int nextStatsMs = 0;
  bool painting = true;
  final opening = Stopwatch();
  final low = Stopwatch();
  Room get room => widget.room;

  DesktopControl get desired => (
    playing: room.shouldPlay,
    rate: room.effectiveRate,
    baseRate: room.rate,
    volume: room.volume,
    revision: state.seekRevision,
  );

  bool current(DesktopPlayer engine) =>
      mounted &&
      identical(player, engine) &&
      state.activeRoom == room &&
      state.sourceRevision == source &&
      state.playbackError == null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    state = RoomUpdates.watch(context, RoomPart.surface);
    painting = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(DesktopSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final resolver = state.resolver;
    if (resolver == null ||
        state.activeRoom != room ||
        state.playbackError != null) {
      _release().ignore();
      return;
    }
    if (source == state.sourceRevision && player != null) {
      if (sent != null && sent != desired && timer?.isActive == true) {
        timer!.cancel();
        timer = Timer(Duration.zero, () => _tick(player!));
      }
      return;
    }
    recovered = false;
    _start(resolver, state.acceleration);
  }

  void _start(StreamResolver resolver, String mode) {
    final closing = _release();
    source = state.sourceRevision;
    final engine = widget.create?.call(mode) ?? GstPlayer(resolver, mode);
    player = engine;
    acquired = 0;
    decoded = 0;
    nextStatsMs = 0;
    frameWait
      ..stop()
      ..reset();
    ended = false;
    low
      ..stop()
      ..reset();
    unawaited(_open(engine, closing));
  }

  Future<void> _open(DesktopPlayer engine, Future<void> closing) async {
    try {
      await closing;
      if (!current(engine)) return;
      state.desktopPhase('Resolving');
      final initial = desired;
      final start = room.video.isLive || room.positionMs <= 0
          ? null
          : room.positionMs;
      await engine
          .open(room.video, room.quality, initial, start)
          .timeout(const Duration(seconds: 25));
      if (!current(engine)) return;
      sent = initial;
      opening
        ..reset()
        ..start();
      setState(() => visible = true);
      state.setAvailableQualities(engine.qualities);
      await _tick(engine);
    } catch (error) {
      _fail(engine, error);
    }
  }

  void _fail(DesktopPlayer engine, Object error) {
    if (!current(engine)) return;
    final reason = switch (error) {
      PlatformException(code: 'renderer') => 'RENDERER',
      StateError(:final message) => message,
      _ => null,
    };
    if (!recovered &&
        state.acceleration == 'auto' &&
        const {'DECODER', 'RENDERER'}.contains(reason)) {
      recovered = true;
      state.desktopPhase('Compatibility recovery: $reason');
      _start(state.resolver!, 'software');
      setState(() {});
      return;
    }
    final failure = error is StreamFailure ? error : null;
    final category = switch (reason) {
      'DECODER' ||
      'RENDERER' ||
      'DENIED' ||
      'TRANSPORT' ||
      'TIMEOUT' ||
      'SEEK' ||
      'PLUGIN' ||
      'AUDIO' ||
      'OPEN' ||
      'STATE' => reason,
      _ => failure?.name ?? (error is TimeoutException ? 'TIMEOUT' : 'RUNTIME'),
    };
    state.desktopPhase('Error: $category');
    WindowsDiagnostics.record('playback.failure', {'category': category});
    final message =
        failure?.message ??
        (error is TimeoutException
            ? desktopError('TIMEOUT')
            : reason != null
            ? desktopError(reason)
            : StreamFailure.runtime.message);
    if (engine is GstPlayer) state.resolver?.invalidate(room.video);
    _release().ignore();
    state.reportPlayback(room, error: message, streamFailure: failure);
  }

  Future<void> _tick(DesktopPlayer engine) async {
    if (!current(engine)) return;
    try {
      final next = desired;
      if (sent != next) {
        final seek = room.video.isLive || sent?.revision == next.revision
            ? null
            : room.positionMs;
        await engine.update(next, seek).timeout(const Duration(seconds: 5));
        if (!current(engine)) return;
        if (seek != null) {
          ended = false;
          frameWait
            ..stop()
            ..reset();
          nextStatsMs = 0;
          opening
            ..reset()
            ..start();
          state.reportBuffer(
            room,
            revision: source,
            buffered: Duration(milliseconds: seek),
            buffering: true,
            percentage: 0,
          );
        }
        sent = next;
      }
      final event = await engine.poll().timeout(const Duration(seconds: 5));
      if (!current(engine)) return;
      if (event?['error'] case final String error) throw StateError(error);
      if (event?['phase'] case final String phase) state.desktopPhase(phase);
      final stale =
          event?['revision'] != null && event!['revision'] != next.revision;
      if (event?['ready'] != true || stale) {
        if (opening.elapsed.inSeconds >= 30) throw TimeoutException('open');
      } else if (desired == next) {
        opening.stop();
        _sample(engine, event!);
      }
      if (current(engine)) {
        final interval = desired != next
            ? 0
            : stale || event?['ready'] != true
            ? 70
            : !next.playing
            ? 700
            : 200;
        timer = Timer(Duration(milliseconds: interval), () => _tick(engine));
      }
    } catch (error) {
      _fail(engine, error);
    }
  }

  void _sample(DesktopPlayer engine, Map<String, dynamic> event) {
    final position = event['position'] as int;
    final duration = (event['duration'] as int) ~/ 1000;
    final playing = event['playing'] == true;
    final percent = (event['percent'] as num).toDouble();
    if (event['low'] == true && playing) {
      low.start();
      if (low.elapsed.inSeconds >= 5) state.suggestAuto(room, source);
    } else {
      low
        ..stop()
        ..reset();
    }
    if (duration > 0 && duration != room.video.durationSec) {
      state.reportPlayback(room, duration: duration);
    }
    if (engine is GstPlayer && event['width'] > 0 && event['height'] > 0) {
      final received = event['acquired'] as int;
      final rendered = event['rendered'] as int;
      if (received != acquired ||
          decoded == rendered ||
          percent < 100 ||
          !playing ||
          !painting ||
          const {
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
          }.contains(WidgetsBinding.instance.lifecycleState)) {
        acquired = received;
        frameWait
          ..stop()
          ..reset();
      } else {
        frameWait.start();
        if (frameWait.elapsed.inSeconds >= 5) throw StateError('RENDERER');
      }
      decoded = rendered;
      final width = event['width'] as int;
      final height = event['height'] as int;
      final size = Size(width.toDouble(), height.toDouble());
      final resized = engine.size != size;
      if (resized) setState(() => engine.size = size);
      final now = engine.clock.elapsedMilliseconds;
      if (resized || now >= nextStatsMs || event['ended'] == true) {
        nextStatsMs = now + 1000;
        final decoder = event['decoder'] as String;
        state.desktopStats = {
          'Renderer': engine.mode == 'software' ? 'CPU / RGBA' : 'D3D11',
          if (event['adapter'] != '') 'GPU': event['adapter'] as String,
          if (event['driver'] != '') 'Driver': event['driver'] as String,
          'Resolve': '${engine.resolveMs} ms',
          if (event['first_frame_ms'] != null)
            'First sample': '${event['first_frame_ms']} ms',
          if (engine.acquiredMs != null)
            'First texture': '${engine.acquiredMs} ms',
          if (engine.advancingMs != null) 'Playing': '${engine.advancingMs} ms',
          if (event['seek_ms'] > 0) 'Last seek': '${event['seek_ms']} ms',
          if (event['bandwidth'] > 0)
            'Download':
                '${(event['bandwidth'] / 1000000).toStringAsFixed(1)} Mbps',
          'Texture frames': '$received',
          'Presentation skips': '${event['skipped']}',
        };
        state.videoStats = (
          width: width,
          height: height,
          fps: (event['fps'] as num).toDouble(),
          rendered: rendered,
          dropped: event['dropped'] as int,
          codec: decoder.isEmpty ? null : decoder,
        );
      }
    }
    state.reportBuffer(
      room,
      revision: source,
      buffered: Duration(milliseconds: event['buffered'] as int),
      buffering: percent < 100,
      percentage: percent,
    );
    if (sent?.revision != state.seekRevision) return;
    state.reportPosition(room, position, advancing: playing);
    if (event['ended'] == true && !ended) {
      ended = true;
      if (room.loopEnabled && state.isHost) {
        state.seekTo(0);
      } else {
        state.completePlayback(
          room,
          position: Duration(milliseconds: position),
        );
      }
    }
  }

  Future<void> _release() async {
    timer?.cancel();
    final old = player;
    player = null;
    visible = false;
    sent = null;
    await old?.close();
  }

  @override
  void dispose() {
    _release().ignore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => visible
      ? player!.view(widget.fit)
      : const ColoredBox(color: Color(0xff000000));
}
