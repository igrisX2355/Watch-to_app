import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/text_styles.dart';
import '../models/models.dart';
import '../services/stream_resolver.dart';
import '../state/app_state.dart';
import 'misc.dart';
import 'buttons.dart';
import 'feedback.dart';
import 'utils_fmt.dart';

/// Command-palette style overlay pinned near the top of the room. Lets the
/// viewer search the catalog (or paste a link) and play a new video *without
/// leaving the room*.
Future<void> showRoomSearch(BuildContext context) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Search and play',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: context.reduceMotion ? Duration.zero : WtMotion.gentle,
    pageBuilder: (c, _, _) => const SafeArea(
      child: Align(alignment: Alignment.topCenter, child: _RoomSearchDialog()),
    ),
    transitionBuilder: (context, animation, _, child) {
      final curve = CurvedAnimation(
        parent: animation,
        curve: WtMotion.emphasized,
      );
      return FadeTransition(
        opacity: curve,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, -0.04),
            end: Offset.zero,
          ).animate(curve),
          child: child,
        ),
      );
    },
  );
}

class _RoomSearchDialog extends StatefulWidget {
  const _RoomSearchDialog();
  @override
  State<_RoomSearchDialog> createState() => _RoomSearchDialogState();
}

class _RoomSearchDialogState extends State<_RoomSearchDialog> {
  final _search = TextEditingController();
  final _link = TextEditingController();
  List<VideoItem> _results = const [];
  bool _loading = true;
  bool _parsing = false;
  Timer? _debounce;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run(''));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _request++;
    _search.dispose();
    _link.dispose();
    super.dispose();
  }

  Future<void> _run(String q) async {
    if (!mounted) return;
    final request = ++_request;
    final state = AppScope.of(context);
    setState(() => _loading = true);
    final r = await state.searchVideos(q);
    if (!mounted || request != _request) return;
    setState(() {
      _results = r;
      _loading = false;
    });
  }

  Future<void> _play(VideoItem v) async {
    final state = AppScope.of(context);
    if (!state.isHost) {
      showWtToast(
        context,
        'Only the host can switch the video',
        icon: Icons.lock_outline_rounded,
        color: context.palette.signalWarning,
      );
      return;
    }
    state.changeVideo(v, play: true);
    Navigator.of(context).pop();
    showWtToast(
      context,
      'Now playing · ${v.title}',
      icon: Icons.play_arrow_rounded,
    );
  }

  void _queue(VideoItem video, {bool next = false}) {
    final state = AppScope.of(context);
    if (!state.isHost) return;
    final added = state.enqueueVideo(video, next: next);
    showWtToast(
      context,
      added
          ? (next
                ? 'Plays next · ${video.title}'
                : 'Added to queue · ${video.title}')
          : 'Already queued',
    );
  }

  Future<void> _playLink() async {
    final state = AppScope.of(context);
    final text = _link.text.trim();
    if (text.isEmpty) return;
    setState(() => _parsing = true);
    final VideoItem? v;
    try {
      v = await state.parseVideo(text);
    } on StreamFailure catch (error) {
      if (!mounted) return;
      setState(() => _parsing = false);
      showWtToast(
        context,
        error.message,
        icon: Icons.error_outline_rounded,
        color: context.palette.signalDanger,
      );
      return;
    }
    if (!mounted) return;
    setState(() => _parsing = false);
    if (v == null) {
      showWtToast(
        context,
        'That doesn\'t look like a playable link',
        icon: Icons.error_outline_rounded,
        color: context.palette.signalDanger,
      );
      return;
    }
    await _play(v);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final state = AppScope.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 12, 12, keyboard + 8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620, maxHeight: 620),
          child: Container(
            decoration: BoxDecoration(
              gradient: p.panel,
              borderRadius: BorderRadius.circular(Radii.xxl),
              border: Border.all(color: p.borderStrong),
              boxShadow: WtElevation.e3(p.isDark),
            ),
            child: CustomScrollView(
              shrinkWrap: true,
              slivers: [
                SliverList.list(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(Spacing.s4),
                      child: Container(
                        decoration: BoxDecoration(
                          color: p.glassRegular,
                          borderRadius: BorderRadius.circular(Radii.md),
                          border: Border.all(color: p.borderHairline),
                        ),
                        child: TextField(
                          controller: _search,
                          autofocus: true,
                          onChanged: (query) {
                            _debounce?.cancel();
                            _request++;
                            _debounce = Timer(
                              const Duration(milliseconds: 300),
                              () => _run(query),
                            );
                          },
                          style: t.bodyL.copyWith(color: p.textPrimary),
                          cursorColor: p.accentBase,
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'Search videos',
                            hintStyle: t.body.copyWith(color: p.textTertiary),
                            prefixIcon: Icon(
                              Icons.search_rounded,
                              size: 20,
                              color: p.textTertiary,
                            ),
                            suffixIcon: IconButton(
                              tooltip: 'Close',
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.close_rounded, size: 20),
                            ),
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 14,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (!state.isHost)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          Spacing.s5,
                          0,
                          Spacing.s5,
                          Spacing.s3,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              size: 14,
                              color: p.signalWarning,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'You can browse freely — the host picks what the room plays.',
                                style: t.caption.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    // link paste row
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Spacing.s4,
                        0,
                        Spacing.s4,
                        Spacing.s2,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 46),
                              decoration: BoxDecoration(
                                color: p.glassThin,
                                borderRadius: BorderRadius.circular(Radii.md),
                                border: Border.all(color: p.borderHairline),
                              ),
                              child: TextField(
                                controller: _link,
                                onSubmitted: (_) => _playLink(),
                                style: t.body.copyWith(color: p.textPrimary),
                                cursorColor: p.accentBase,
                                decoration: InputDecoration(
                                  isDense: true,
                                  hintText: 'Paste a YouTube link',
                                  hintStyle: t.caption.copyWith(
                                    color: p.textTertiary,
                                  ),
                                  prefixIcon: Icon(
                                    Icons.link_rounded,
                                    size: 18,
                                    color: p.textTertiary,
                                  ),
                                  border: InputBorder.none,
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 11,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: Spacing.s2),
                          WtButton(
                            label: 'Play',
                            loading: _parsing,
                            onPressed: _playLink,
                          ),
                        ],
                      ),
                    ),
                    Divider(color: p.borderHairline, height: 10),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    else if (_results.isEmpty)
                      const EmptyState(
                        compact: true,
                        icon: Icons.search_off_rounded,
                        title: 'No matches',
                        message: 'Try another title or paste a link above.',
                      ),
                  ],
                ),
                if (!_loading)
                  SliverPadding(
                    padding: const EdgeInsets.all(10),
                    sliver: SliverList.builder(
                      itemCount: _results.length,
                      itemBuilder: (context, index) {
                        final video = _results[index];
                        return _ResultRow(
                          video: video,
                          onPlay: () => _play(video),
                          canPlay: state.isHost,
                          onQueue: ({required bool next}) =>
                              _queue(video, next: next),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ResultRow extends StatefulWidget {
  const _ResultRow({
    required this.video,
    required this.onPlay,
    required this.canPlay,
    required this.onQueue,
  });
  final VideoItem video;
  final VoidCallback onPlay;
  final bool canPlay;
  final void Function({required bool next}) onQueue;
  @override
  State<_ResultRow> createState() => _ResultRowState();
}

class _ResultRowState extends State<_ResultRow> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final v = widget.video;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onPlay,
        child: AnimatedContainer(
          duration: context.reduceMotion ? Duration.zero : WtMotion.fast,
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.all(Spacing.s2),
          decoration: BoxDecoration(
            color: _hover ? p.glassRegular : Colors.transparent,
            borderRadius: BorderRadius.circular(Radii.md),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 96,
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: PosterArt(
                    seed: v.posterSeed,
                    thumbnail: v.thumbnail,
                    radius: Radii.sm,
                  ),
                ),
              ),
              const SizedBox(width: Spacing.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v.title,
                      style: t.label.copyWith(color: p.textPrimary),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${v.channel} · ${formatDuration(v.durationSec)}',
                      style: t.caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Spacing.s2),
              if (widget.canPlay)
                PopupMenuButton<String>(
                  tooltip: 'Video options',
                  icon: Icon(Icons.more_vert_rounded, color: p.accentStrong),
                  onSelected: (action) {
                    if (action == 'play') {
                      widget.onPlay();
                    } else {
                      widget.onQueue(next: action == 'next');
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(value: 'play', child: Text('Play now')),
                    PopupMenuItem(value: 'next', child: Text('Play next')),
                    PopupMenuItem(value: 'queue', child: Text('Add to queue')),
                  ],
                )
              else
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: p.accentSoft,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    widget.canPlay
                        ? Icons.play_arrow_rounded
                        : Icons.lock_outline_rounded,
                    size: 18,
                    color: p.accentStrong,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
