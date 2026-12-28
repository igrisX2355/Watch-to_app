import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/models.dart';
import '../services/desktop_player.dart';
import '../services/stream_resolver.dart';
import '../state/app_state.dart';

class DesktopSurface extends StatefulWidget {
  const DesktopSurface({
    super.key,
    required this.room,
    required this.fit,
    this.create,
  });
  final Room room;
  final BoxFit fit;
  final DesktopPlayer Function(bool official)? create;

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
  final opening = Stopwatch();
  final low = Stopwatch();
  Room get room => widget.room;

  DesktopControl get desired => (
    playing: room.shouldPlay,
    rate: state.embeddedVideo ? room.rate : room.effectiveRate,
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
    state = AppScope.of(context);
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
    if (source == state.sourceRevision && player != null) return;
    final closing = _release();
    source = state.sourceRevision;
    final engine =
        widget.create?.call(state.embeddedVideo) ??
        (state.embeddedVideo ? OfficialPlayer() : GstPlayer(resolver));
    player = engine;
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
    final failure = error is StreamFailure ? error : null;
    final message =
        failure?.message ??
        (error is TimeoutException
            ? desktopError('TIMEOUT')
            : error is StateError
            ? desktopError(error.message)
            : state.embeddedVideo
            ? 'Cannot start the YouTube player. Check the WebView2 runtime.'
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
        if (seek != null) ended = false;
        sent = next;
      }
      final event = await engine.poll().timeout(const Duration(seconds: 5));
      if (!current(engine)) return;
      if (event?['error'] case final String error) throw StateError(error);
      if (event?['ready'] != true) {
        if (opening.elapsed.inSeconds >= 30) throw TimeoutException('open');
      } else if (desired == next) {
        opening.stop();
        _sample(engine, event!);
      }
      if (current(engine)) {
        timer = Timer(const Duration(milliseconds: 150), () => _tick(engine));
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
      final width = event['width'] as int;
      final height = event['height'] as int;
      final size = Size(width.toDouble(), height.toDouble());
      if (engine.size != size) setState(() => engine.size = size);
      state.videoStats = (
        width: width,
        height: height,
        fps: (event['fps'] as num).toDouble(),
        rendered: event['rendered'] as int,
        dropped: event['dropped'] as int,
        codec: null,
      );
    }
    if (state.embeddedVideo) {
      state.setWaitingForGesture(event['blocked'] == true);
      final rates = event['rates'] as List? ?? const [];
      state.setDesktopRates(kPlaybackSpeeds.where(rates.contains).toList());
      if (event['interactive'] == true &&
          !room.scheduled &&
          !room.pausedForPeer) {
        if (playing != room.playing) {
          if (state.isHost) {
            state.togglePlayback();
          } else {
            sent = null;
          }
        }
        if (event['jump'] == true && !room.video.isLive) {
          if (state.isHost) {
            state.seekTo(position ~/ 1000);
          } else {
            sent = null;
          }
        }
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
