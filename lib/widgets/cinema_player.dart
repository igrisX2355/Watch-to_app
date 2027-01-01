import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../state/room_updates.dart';
import '../theme/tokens.dart';
import '../utils/utils.dart';
import 'player_settings_sheet.dart';
import 'reaction_picker.dart';
import '../soul_night/appearance.dart';
import '../soul_night/living_motion.dart';
import '../soul_night/prism_social_activity.dart' show LivingChange;
import 'sync_badge.dart';

Future<void> openYouTubeVideo(BuildContext context, AppState state) async {
  final id = state.youtubeHandoffId;
  if (id == null) return;
  try {
    await const MethodChannel('watchto/player')
        .invokeMethod<void>('openYouTube', id);
  } on PlatformException {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not open YouTube in your browser.')),
    );
  } on MissingPluginException {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Update the Windows player to open YouTube.'),
      ),
    );
  }
}

class CinemaPlayer extends StatefulWidget {
  const CinemaPlayer({
    super.key,
    required this.room,
    required this.surface,
    required this.fullscreen,
    required this.barrage,
    required this.onFullscreen,
    required this.onBarrage,
  });

  final Room room;
  final Widget surface;
  final bool fullscreen;
  final bool barrage;
  final VoidCallback onFullscreen;
  final VoidCallback onBarrage;

  @override
  State<CinemaPlayer> createState() => _CinemaPlayerState();
}

class _CinemaPlayerState extends State<CinemaPlayer> {
  Timer? _timer;
  bool _visible = true;
  bool _accessible = false;
  bool? _playing;
  double? _preview;
  int? _revision;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = widget.fullscreen
        ? AppScope.of(context)
        : RoomUpdates.watch(context, RoomPart.controls);
    final accessible = MediaQuery.accessibleNavigationOf(context);
    final changed = accessible != _accessible;
    _accessible = accessible;
    if (_playing != widget.room.playing || _revision != state.sourceRevision) {
      _playing = widget.room.playing;
      _revision = state.sourceRevision;
      _preview = null;
      _visible = true;
      _schedule();
    } else if (changed) {
      _visible = true;
      _schedule();
    }
  }

  void _schedule() {
    _timer?.cancel();
    if (!widget.room.playing || _accessible) {
      return;
    }
    _timer = Timer(const Duration(seconds: 2), () {
      if (_preview == null && _visible) setState(() => _visible = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.fullscreen
        ? AppScope.of(context)
        : RoomUpdates.watch(context, RoomPart.controls);
    final room = widget.room;
    final full = widget.fullscreen;
    final liveMic = state.self?.voiceState == VoiceState.live;
    final duration = room.video.durationSec;
    double position() =>
        (_preview ?? room.positionSec.toDouble()).clamp(0, duration).toDouble();
    final timeline = _visible
        ? state.playbackProgress
        : const AlwaysStoppedAnimation<int>(0);
    final canSeek = state.isHost && duration > 0 && !room.video.isLive;
    final failed = state.playbackError != null;
    final revision = state.sourceRevision;
    void activate() {
      if (state.youtubeHandoffId != null) {
        unawaited(openYouTubeVideo(context, state));
      } else if (failed) {
        state.retryPlayback(room);
      } else {
        setState(() => _visible = !_visible || !room.playing);
      }
    }

    final accent = context.soulNight
        ? WatchtoPalette.night
        : WatchtoPalette.dark;
    return ColoredBox(
      color: Colors.black,
      child: Listener(
        onPointerDown: (_) => _timer?.cancel(),
        onPointerUp: (_) => _schedule(),
        onPointerCancel: (_) => _schedule(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: activate,
          child: Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(child: RepaintBoundary(child: widget.surface)),
              if (full && !state.solo && widget.barrage)
                Positioned(
                  top: MediaQuery.paddingOf(context).top + 56,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: RepaintBoundary(child: _FlyingChat(room: room)),
                  ),
                ),
              ExcludeFocus(
                excluding: !_visible,
                child: IgnorePointer(
                  ignoring: !_visible,
                  child: AnimatedOpacity(
                    opacity: _visible ? 1 : 0,
                    duration: context.reduceMotion
                        ? Duration.zero
                        : WtMotion.fast,
                    child: LivingChrome(
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0xa3060411),
                              Colors.transparent,
                              Colors.transparent,
                              Color(0xee050410),
                            ],
                            stops: [0, .33, .48, 1],
                          ),
                        ),
                        child: SafeArea(
                          top: full,
                          bottom: full,
                          child: LayoutBuilder(
                            builder: (context, bounds) {
                              final small = bounds.maxHeight < 190;
                              final short = bounds.maxHeight < 168;
                              final narrow = bounds.maxWidth < 340;
                              final edge = full ? 16.0 : 8.0;
                              final transportSize = small
                                  ? 44.0
                                  : full
                                  ? 76.0
                                  : 58.0;
                              final slider = SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  thumbColor: Colors.white,
                                  trackHeight: 4,
                                  activeTrackColor: accent.accentBase,
                                  inactiveTrackColor: Colors.white30,
                                  disabledActiveTrackColor: accent.accentBase,
                                  disabledInactiveTrackColor: Colors.white24,
                                  disabledThumbColor: Colors.white70,
                                  overlayShape: const RoundSliderOverlayShape(
                                    overlayRadius: 12,
                                  ),
                                ),
                                child: ListenableBuilder(
                                  listenable: timeline,
                                  builder: (context, _) => Slider(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                    secondaryActiveColor: Colors.white54,
                                    value: position(),
                                    max: duration > 0 ? duration.toDouble() : 1,
                                    secondaryTrackValue: state.bufferedUntilSec
                                        .clamp(0, duration)
                                        .toDouble(),
                                    onChanged: canSeek
                                        ? (value) =>
                                              setState(() => _preview = value)
                                        : null,
                                    onChangeEnd: canSeek
                                        ? (value) {
                                            setState(() => _preview = null);
                                            state.seekTo(value.round());
                                            _schedule();
                                          }
                                        : null,
                                  ),
                                ),
                              );
                              return Padding(
                                padding: EdgeInsets.symmetric(horizontal: edge),
                                child: Stack(
                                  children: [
                                    Positioned(
                                      top: full ? 10 : 4,
                                      left: 4,
                                      right: 0,
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Align(
                                              alignment: Alignment.centerLeft,
                                              child:
                                                  (!state.solo ||
                                                          state.buffering) &&
                                                      !state.showAuto
                                                  ? SyncBadge(
                                                      state:
                                                          state.buffering ||
                                                              state.connection !=
                                                                  ConnectionStatus
                                                                      .connected
                                                          ? SyncState.buffering
                                                          : SyncState.inSync,
                                                      dense: true,
                                                      bufferingPercent: state
                                                          .bufferingProgress,
                                                    )
                                                  : null,
                                            ),
                                          ),
                                          if (full && !state.solo) ...[
                                            _Control(
                                              widget.barrage
                                                  ? 'Hide flying chat'
                                                  : 'Show flying chat',
                                              widget.barrage
                                                  ? Icons.speaker_notes_rounded
                                                  : Icons
                                                        .speaker_notes_off_rounded,
                                              widget.onBarrage,
                                            ),
                                            _Control(
                                              'Reactions',
                                              Icons.add_reaction_outlined,
                                              () => showReactions(context),
                                            ),
                                          ],
                                          _Control(
                                            full
                                                ? 'Exit fullscreen'
                                                : 'Fullscreen',
                                            full
                                                ? Icons.fullscreen_exit_rounded
                                                : Icons.fullscreen_rounded,
                                            widget.onFullscreen,
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (state.isHost && !failed)
                                      Align(
                                        alignment: short
                                            ? const Alignment(0, -.65)
                                            : full
                                            ? Alignment.center
                                            : const Alignment(0, -.17),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (canSeek)
                                              _Control(
                                                'Back 10s',
                                                Icons.replay_10_rounded,
                                                () => state.skip(-10),
                                                size: short ? 38 : 44,
                                              ),
                                            Padding(
                                              padding: EdgeInsets.symmetric(
                                                horizontal: short
                                                    ? 2
                                                    : full
                                                    ? 22
                                                    : 12,
                                              ),
                                              child: _Control(
                                                room.wantsPlay
                                                    ? 'Pause'
                                                    : 'Play',
                                                room.wantsPlay
                                                    ? Icons.pause_rounded
                                                    : Icons.play_arrow_rounded,
                                                state.togglePlayback,
                                                size: transportSize,
                                                primary: true,
                                              ),
                                            ),
                                            if (canSeek)
                                              _Control(
                                                'Forward 10s',
                                                Icons.forward_10_rounded,
                                                () => state.skip(10),
                                                size: short ? 38 : 44,
                                              ),
                                          ],
                                        ),
                                      ),
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: full ? 4 : 0,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          SizedBox(
                                            height: small ? 24 : 32,
                                            child: LivingControl(
                                              fixed: true,
                                              enabled: canSeek,
                                              child: slider,
                                            ),
                                          ),
                                          Row(
                                            children: [
                                              const SizedBox(width: 6),
                                              Expanded(
                                                child: FittedBox(
                                                  alignment:
                                                      Alignment.centerLeft,
                                                  fit: BoxFit.scaleDown,
                                                  child: ListenableBuilder(
                                                    listenable: timeline,
                                                    builder: (context, _) => Text(
                                                      '${formatDuration(position().round())} / ${formatDuration(duration)}',
                                                      style: const TextStyle(
                                                        fontSize: 13,
                                                        fontWeight:
                                                            FontWeight.w500,
                                                        color: Colors.white,
                                                        fontFeatures: [
                                                          FontFeature.tabularFigures(),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              LivingControl(
                                                child: TextButton(
                                                  style: TextButton.styleFrom(
                                                    foregroundColor:
                                                        Colors.white,
                                                    minimumSize: const Size(
                                                      44,
                                                      40,
                                                    ),
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 6,
                                                        ),
                                                    tapTargetSize:
                                                        MaterialTapTargetSize
                                                            .shrinkWrap,
                                                  ),
                                                  onPressed: () =>
                                                      showPlayerSettings(
                                                        context,
                                                      ),
                                                  child: Text('${room.rate}×'),
                                                ),
                                              ),
                                              _Control(
                                                'Captions',
                                                Icons.closed_caption_rounded,
                                                state.toggleCaptions,
                                                active: room.captionsOn,
                                                flat: true,
                                                size: narrow ? 40 : 44,
                                              ),
                                              _Control(
                                                'Playback options',
                                                Icons.tune_rounded,
                                                () =>
                                                    showPlayerSettings(context),
                                                flat: true,
                                                size: narrow ? 40 : 44,
                                              ),
                                              if (full && room.allowVoice)
                                                const SizedBox(width: 48),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (isWindowsDesktop && failed)
                Center(
                  child: FractionallySizedBox(
                    widthFactor: .9,
                    heightFactor: .45,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(
                        width: 350,
                        child: Semantics(
                          liveRegion: true,
                          child: TextButton(
                            onPressed: activate,
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                            ),
                            child: Text(
                              state.youtubeHandoffId == null
                                  ? '${state.playbackError}\nTap to retry'
                                  : '${state.playbackError}\nOpen in YouTube · Browser playback won’t sync with the room.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (state.showAuto && state.activeRoom == room)
                SafeArea(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: _visible ? (full && !state.solo ? 170 : 68) : 0,
                    ),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Material(
                        color: const Color(0xf0202030),
                        borderRadius: BorderRadius.circular(12),
                        child: LivingChrome(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  child: Text(
                                    failed
                                        ? '${room.quality} failed'
                                        : 'Low buffer at ${room.quality}',
                                    style: const TextStyle(color: Colors.white),
                                  ),
                                ),
                                LivingControl(
                                  child: TextButton(
                                    onPressed: () => state.respondToAuto(
                                      room,
                                      revision,
                                      accept: false,
                                    ),
                                    child: const Text(
                                      'Keep',
                                      style: TextStyle(color: Colors.white),
                                    ),
                                  ),
                                ),
                                LivingControl(
                                  child: FilledButton(
                                    onPressed: () => state.respondToAuto(
                                      room,
                                      revision,
                                      accept: true,
                                    ),
                                    child: const Text('Use Auto'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (full && room.allowVoice && state.self != null)
                Positioned(
                  right: 8,
                  bottom: 4,
                  child: SafeArea(
                    top: false,
                    left: false,
                    child: LivingChrome(
                      child: LivingControl(
                        selected: liveMic,
                        child: IconButton.filled(
                          key: const ValueKey('fullscreen-mic'),
                          tooltip: liveMic ? 'Mute' : 'Unmute',
                          onPressed: state.toggleSelfMute,
                          style: IconButton.styleFrom(
                            backgroundColor: liveMic
                                ? accent.signalSync
                                : Colors.black54,
                            foregroundColor: liveMic
                                ? Colors.black
                                : Colors.white,
                            side: const BorderSide(color: Colors.white38),
                          ),
                          icon: LivingChange(
                            value: liveMic,
                            child: Icon(
                              liveMic
                                  ? Icons.mic_rounded
                                  : Icons.mic_off_rounded,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Control extends StatelessWidget {
  const _Control(
    this.label,
    this.icon,
    this.onPressed, {
    this.size = 44,
    this.primary = false,
    this.flat = false,
    this.active = false,
  });
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final double size;
  final bool primary;
  final bool flat;
  final bool active;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: flat ? 0 : 3),
    child: LivingControl(
      selected: active,
      child: IconButton(
        tooltip: label,
        onPressed: onPressed,
        icon: LivingChange(value: icon, child: Icon(icon)),
        iconSize: primary ? size * .59 : WtSize.glyph,
        style: IconButton.styleFrom(
          fixedSize: Size.square(size),
          minimumSize: Size.square(size),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: active
              ? WatchtoPalette.dark.accentStrong
              : Colors.white,
          backgroundColor: flat
              ? Colors.transparent
              : primary
              ? const Color(0xcb271c40)
              : const Color(0xa1100d21),
          side: flat
              ? null
              : BorderSide(color: primary ? Colors.white38 : Colors.white24),
          shape: const CircleBorder(),
        ),
      ),
    ),
  );
}

class _FlyingChat extends StatefulWidget {
  const _FlyingChat({required this.room});
  final Room room;

  @override
  State<_FlyingChat> createState() => _FlyingChatState();
}

class _FlyingChatState extends State<_FlyingChat> {
  static const _displayTime = Duration(seconds: 5);
  static const _historyWindow = 130;
  final _seen = <String>{};
  final _pending = Queue<ChatMessage>();
  Timer? _timer;

  bool _isPending(ChatMessage message) => message.id.startsWith('pending-');

  String _messageId(ChatMessage message) => _isPending(message)
      ? message.id.substring('pending-'.length)
      : message.id;

  Iterable<ChatMessage> get _recent {
    final messages = widget.room.messages;
    return messages.length > _historyWindow
        ? messages.skip(messages.length - _historyWindow)
        : messages;
  }

  @override
  void initState() {
    super.initState();
    _seen.addAll(_recent.map(_messageId));
  }

  @override
  void didUpdateWidget(_FlyingChat oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.room != widget.room) {
      _timer?.cancel();
      _timer = null;
      _pending.clear();
      _seen
        ..clear()
        ..addAll(_recent.map(_messageId));
      return;
    }
    final recent = _recent.toList();
    if (_pending.any(_isPending)) {
      final retained = recent.map(_messageId).toSet();
      final current = _pending.first;
      _pending.removeWhere(
        (message) =>
            _isPending(message) && !retained.contains(_messageId(message)),
      );
      if (_pending.isEmpty || _pending.first != current) {
        _timer?.cancel();
        _timer = null;
      }
    }
    for (final message in recent) {
      if (_seen.add(_messageId(message)) &&
          message.showBarrage &&
          !message.isSystem &&
          _pending.length < 6) {
        _pending.add(message);
      }
    }
    while (_seen.length > _historyWindow * 2) {
      _seen.remove(_seen.first);
    }
    _scheduleNext();
  }

  void _scheduleNext() {
    if (_timer != null || _pending.isEmpty) return;
    _timer = Timer(_displayTime, () {
      _timer = null;
      setState(() => _pending.removeFirst());
      _scheduleNext();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_pending.isEmpty) return const SizedBox.shrink();
    final message = _pending.first;
    final still =
        context.reduceMotion || (context.soulNight && !context.animateSouls);
    final notification = Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white24),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Text(
            '${message.authorName}  ·  ${message.text}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: message.isOwn ? const Color(0xffffce82) : Colors.white,
            ),
          ),
        ),
      ),
    );
    if (still) return notification;
    return ClipRect(
      child: TweenAnimationBuilder<double>(
        key: ObjectKey(message),
        tween: Tween(begin: 0, end: 1),
        duration: _displayTime,
        builder: (context, progress, child) => FractionalTranslation(
          translation: Offset(1 - 2 * progress, 0),
          child: child,
        ),
        child: notification,
      ),
    );
  }
}
