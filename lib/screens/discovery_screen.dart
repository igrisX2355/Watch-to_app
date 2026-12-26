import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/text_styles.dart';
import '../widgets/inputs.dart';
import '../widgets/wordmark.dart';
import '../widgets/cards.dart';
import '../widgets/misc.dart';
import '../state/app_state.dart';
import '../routing/nav.dart';
import '../routing/routes.dart';
import '../models/models.dart';
import 'room_screen.dart';

class DiscoveryScreen extends StatefulWidget {
  const DiscoveryScreen({super.key});
  @override
  State<DiscoveryScreen> createState() => _DiscoveryScreenState();
}

class _DiscoveryScreenState extends State<DiscoveryScreen> {
  final _search = TextEditingController();
  String _filter = 'All';
  String _query = '';
  List<VideoItem>? _results;
  Timer? _debounce;
  int _request = 0;
  bool _searching = false;

  void _searchVideos(String query) {
    _debounce?.cancel();
    final request = ++_request;
    setState(() {
      _query = query;
      _searching = query.trim().isNotEmpty;
      if (!_searching) _results = null;
    });
    if (query.trim().isEmpty) return;
    final state = AppScope.of(context);
    _debounce = Timer(const Duration(milliseconds: 200), () async {
      final results = await state.searchVideos(query);
      if (!mounted || request != _request) return;
      setState(() {
        _results = results;
        _searching = false;
      });
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _startFromVideo(VideoItem v) {
    FocusScope.of(context).unfocus();
    AppScope.of(context).watchAlone(v);
    Navigator.of(context).push(fadeRoute(const RoomScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = context.palette;
    final t = context.type;
    final compact = context.isCompact;

    final videos = (_results ?? state.trending)
        .where((video) => _filter != 'Live' || video.isLive)
        .toList();
    final rooms = state.publicRooms
        .where(
          (r) =>
              _query.isEmpty ||
              r.name.toLowerCase().contains(_query.toLowerCase()),
        )
        .toList();

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: context.pageInsets,
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Row(
                children: [
                  if (context.isMedium) ...[
                    const WatchMark(size: 36),
                    const SizedBox(width: 10),
                  ],
                  Expanded(child: Text('Discover', style: t.h1)),
                  if (!compact)
                    Flexible(
                      child: WtSearchField(
                        controller: _search,
                        onChanged: _searchVideos,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Play now. Invite friends anytime.',
                style: t.body.copyWith(color: p.textSecondary),
              ),
              if (compact) ...[
                const SizedBox(height: 18),
                WtSearchField(controller: _search, onChanged: _searchVideos),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final filter in ['All', 'Live'])
                    WtChip(
                      label: filter,
                      icon: filter == 'Live' ? Icons.sensors_rounded : null,
                      selected: _filter == filter,
                      onTap: () => setState(() => _filter = filter),
                    ),
                ],
              ),
              const SizedBox(height: 22),
              if (_query.isEmpty && state.demoCatalog)
                Row(
                  children: [
                    Icon(
                      Icons.cloud_off_outlined,
                      color: p.signalWarning,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Demo catalog · backend unavailable',
                        style: t.caption,
                      ),
                    ),
                  ],
                )
              else
                SectionHeader(
                  title: _query.isNotEmpty
                      ? 'Search results'
                      : 'Popular on Watchto',
                ),
              const SizedBox(height: 12),
              if (_searching)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                _videoGrid(context, videos),
              const SizedBox(height: Spacing.s8),
              SectionHeader(title: 'Live rooms'),
              const SizedBox(height: Spacing.s4),
              if (rooms.isEmpty)
                EmptyState(
                  compact: true,
                  icon: Icons.search_off_rounded,
                  title: 'No rooms match',
                  message: 'Try a different search or start your own.',
                )
              else
                Wrap(
                  spacing: Spacing.s4,
                  runSpacing: Spacing.s5,
                  children: rooms
                      .map<Widget>(
                        (r) => SizedBox(
                          width: compact ? double.infinity : 300,
                          child: RoomCard(
                            room: r,
                            onJoin: () => openRoom(context, r),
                          ),
                        ),
                      )
                      .toList(),
                ),
              const SizedBox(height: Spacing.s10),
            ]),
          ),
        ),
      ],
    );
  }

  Widget _videoGrid(BuildContext context, List<VideoItem> videos) {
    if (videos.isEmpty) {
      return EmptyState(
        compact: true,
        icon: Icons.search_off_rounded,
        title: 'No results',
        message: 'Nothing matched “$_query”.',
      );
    }
    return LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth > 1100
            ? 4
            : (c.maxWidth > 720
                  ? 3
                  : c.maxWidth > 480
                  ? 2
                  : 1);
        final width = (c.maxWidth - (cols - 1) * Spacing.s4) / cols;
        final feature = _query.isEmpty;
        return Wrap(
          spacing: Spacing.s4,
          runSpacing: Spacing.s5,
          children: [
            if (feature)
              VideoCard(
                video: videos.first,
                onStart: () => _startFromVideo(videos.first),
                featured: true,
              ),
            for (final video in videos.skip(feature ? 1 : 0))
              VideoCard(
                width: width,
                video: video,
                inline: cols == 1,
                onStart: () => _startFromVideo(video),
              ),
          ],
        );
      },
    );
  }
}
