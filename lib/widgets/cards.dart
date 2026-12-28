import 'dart:async';

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../utils/utils.dart' show isWindowsDesktop;
import '../theme/tokens.dart';
import '../theme/text_styles.dart';
import 'avatar.dart';
import 'misc.dart';
import 'buttons.dart';
import 'utils_fmt.dart';

class RoomCard extends StatelessWidget {
  const RoomCard({
    super.key,
    required this.room,
    required this.onJoin,
    this.width,
  });
  final Room room;
  final VoidCallback onJoin;
  final double? width;
  @override
  Widget build(BuildContext context) {
    final type = context.type;
    final closing = room.isDormant;
    final remaining = formatDuration(room.timeToClose.inSeconds);
    return SizedBox(
      width: width,
      child: _MediaLink(
        onTap: onJoin,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 2,
              child: PosterArt(
                seed: room.video.posterSeed,
                thumbnail: room.video.thumbnail,
                child: Stack(
                  children: [
                    Positioned(
                      top: 10,
                      left: 10,
                      child: LiveBadge(
                        label: closing
                            ? remaining
                            : room.playing
                            ? 'LIVE'
                            : 'PAUSED',
                      ),
                    ),
                    Positioned(
                      left: 10,
                      bottom: 10,
                      child: AvatarStack(
                        participants: room.participants,
                        size: 24,
                      ),
                    ),
                    if (closing)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: LinearProgressIndicator(
                          value: room.closingFraction,
                          color: WatchtoPalette.dark.signalWarning,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              room.name,
              style: type.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 3),
            Text(
              '${room.video.title} · ${room.host?.name ?? 'Host'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.caption,
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  closing ? Icons.timer_outlined : Icons.groups_outlined,
                  size: 16,
                  color: closing
                      ? context.palette.signalWarning
                      : context.palette.accentStrong,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    closing
                        ? 'Closes in $remaining'
                        : '${room.participants.length} watching',
                    style: type.caption.copyWith(
                      color: closing
                          ? context.palette.signalWarning
                          : context.palette.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MediaLink extends StatelessWidget {
  const _MediaLink({required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: Stack(
        children: [
          child,
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(Radii.md),
                hoverColor: Colors.white10,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class ContinueCard extends StatelessWidget {
  const ContinueCard({super.key, required this.room, required this.onJoin});
  final Room room;
  final VoidCallback onJoin;
  @override
  Widget build(BuildContext context) =>
      _MediaHero(video: room.video, room: room, onTap: onJoin);
}

class _MediaHero extends StatelessWidget {
  const _MediaHero({required this.video, this.room, required this.onTap});
  final Room? room;
  final VideoItem video;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final type = context.type;
    final progress = room == null || video.durationSec == 0
        ? 0.0
        : (room!.positionSec / video.durationSec).clamp(0.0, 1.0);
    final position = room == null
        ? ''
        : '${formatDuration(room!.positionSec)} / ';
    return LayoutBuilder(
      builder: (context, bounds) {
        final wide = bounds.maxWidth >= 600;
        return _MediaLink(
          onTap: onTap,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Radii.lg),
            child: Stack(
              children: [
                Positioned.fill(
                  child: PosterArt(
                    seed: video.posterSeed,
                    thumbnail: video.thumbnail,
                    radius: 0,
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: wide
                            ? Alignment.centerLeft
                            : Alignment.bottomCenter,
                        end: wide ? Alignment.centerRight : Alignment.topCenter,
                        colors: const [
                          Color(0xf0050513),
                          Color(0x80060616),
                          Colors.transparent,
                        ],
                        stops: const [0, .32, .72],
                      ),
                    ),
                  ),
                ),
                Container(
                  constraints: BoxConstraints(minHeight: wide ? 250 : 208),
                  padding: EdgeInsets.all(wide ? 30 : 18),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white24),
                    borderRadius: BorderRadius.circular(Radii.lg),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (room == null && video.isLive)
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: LiveBadge(),
                        ),
                      const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  room?.name ?? video.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: (wide ? type.h1 : type.h2).copyWith(
                                    color: Colors.white,
                                    shadows: const [
                                      Shadow(
                                        blurRadius: 9,
                                        color: Colors.black,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  room == null
                                      ? '${video.channel}  ·  ${formatDuration(video.durationSec)}'
                                      : video.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: type.label.copyWith(
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Container(
                            width: 50,
                            height: 50,
                            decoration: BoxDecoration(
                              gradient: context.palette.action,
                              borderRadius: BorderRadius.circular(Radii.md),
                              border: Border.all(color: Colors.white30),
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              size: 32,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                      if (room != null) ...[
                        const SizedBox(height: 18),
                        LinearProgressIndicator(
                          value: progress,
                          backgroundColor: Colors.white24,
                          color: WatchtoPalette.dark.accentBase,
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '$position${formatDuration(video.durationSec)}',
                                style: type.mono.copyWith(color: Colors.white),
                              ),
                            ),
                            Text(
                              'Rejoin',
                              style: type.label.copyWith(color: Colors.white),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: Colors.white,
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class VideoCard extends StatelessWidget {
  const VideoCard({
    super.key,
    required this.video,
    required this.onStart,
    this.width,
    this.featured = false,
    this.inline = false,
  });
  final VideoItem video;
  final VoidCallback onStart;
  final double? width;
  final bool featured;
  final bool inline;
  @override
  Widget build(BuildContext context) {
    final card = _content(context);
    if (!isWindowsDesktop || !video.fromYouTube || video.isLive) return card;
    return _HoverPreview(key: ValueKey(video.id), video: video, child: card);
  }

  Widget _content(BuildContext context) {
    if (featured) return _MediaHero(video: video, onTap: onStart);
    final type = context.type;
    final art = AspectRatio(
      aspectRatio: 16 / 9,
      child: PosterArt(
        seed: video.posterSeed,
        thumbnail: video.thumbnail,
        radius: inline ? Radii.sm : Radii.md,
        child: Align(
          alignment: Alignment.bottomRight,
          child: Container(
            margin: const EdgeInsets.all(6),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.black87,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              formatDuration(video.durationSec),
              style: type.caption.copyWith(color: Colors.white),
            ),
          ),
        ),
      ),
    );
    final description = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          video.title,
          style: inline
              ? type.bodyL.copyWith(fontWeight: FontWeight.w600)
              : type.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        Text(
          video.channel,
          style: type.caption,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
    return SizedBox(
      width: width,
      child: _MediaLink(
        onTap: onStart,
        child: inline
            ? Row(
                children: [
                  Flexible(flex: 4, child: art),
                  const SizedBox(width: 14),
                  Expanded(flex: 6, child: description),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [art, const SizedBox(height: 10), description],
              ),
      ),
    );
  }
}

class _HoverPreview extends StatefulWidget {
  const _HoverPreview({super.key, required this.video, required this.child});
  final VideoItem video;
  final Widget child;

  @override
  State<_HoverPreview> createState() => _HoverPreviewState();
}

class _HoverPreviewState extends State<_HoverPreview> {
  Timer? _delay;

  @override
  void dispose() {
    _delay?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) {
      _delay?.cancel();
      _delay = Timer(const Duration(milliseconds: 350), () {
        final state = context.getInheritedWidgetOfExactType<AppScope>()?.notifier;
        unawaited(state?.resolver?.warm(widget.video));
      });
    },
    onExit: (_) => _delay?.cancel(),
    child: widget.child,
  );
}

class WtIconAction extends StatelessWidget {
  const WtIconAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  @override
  Widget build(BuildContext context) => WtIconButton(
    icon: icon,
    tooltip: tooltip,
    onPressed: onTap,
    active: active,
  );
}
