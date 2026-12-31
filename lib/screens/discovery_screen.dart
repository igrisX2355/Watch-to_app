import 'package:flutter/material.dart';

import '../soul_night/living_motion.dart';
import '../soul_night/living_surfaces.dart';

import '../theme/tokens.dart';
import '../soul_night/appearance.dart';
import '../theme/text_styles.dart';
import '../widgets/inputs.dart';
import '../widgets/wordmark.dart';
import '../widgets/cards.dart';
import '../widgets/video_feed_view.dart';
import '../widgets/misc.dart';
import '../state/app_state.dart';
import '../routing/nav.dart';
import '../routing/routes.dart';
import '../models/models.dart';
import 'room_screen.dart';

class DiscoveryScreen extends StatefulWidget {
  const DiscoveryScreen({super.key, this.homeHeader});
  final Widget? homeHeader;
  @override
  State<DiscoveryScreen> createState() => _DiscoveryScreenState();
}

class _DiscoveryScreenState extends State<DiscoveryScreen> {
  final _search = TextEditingController();
  String _filter = 'All';
  String _query = '';
  void _searchVideos(String query) => setState(() => _query = query.trim());

  @override
  void initState() {
    super.initState();
    if (widget.homeHeader != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) AppScope.of(context).loadHome();
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _startFromVideo(VideoItem v) {
    FocusScope.of(context).unfocus();
    AppScope.of(context).watchAlone(v);
    Navigator.of(context).push(fadeRoute(const RoomScreen(), stationaryPlayer: true));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = context.palette;
    final t = context.type;
    final compact = context.isCompact;

    final rooms = state.publicRooms
        .where(
          (r) =>
              _query.isEmpty ||
              r.name.toLowerCase().contains(_query.toLowerCase()),
        )
        .toList();

    return VideoFeedView(
      query: _query,
      fillViewport: _filter != 'Live',
      builder: (feed, scroll) {
        final videos = _filter == 'Live'
            ? feed.items.where((video) => video.isLive).toList()
            : feed.items;
        final insets = context.pageInsets;
        return CustomScrollView(
          controller: scroll,
          slivers: [
            SliverPadding(
              padding: insets.copyWith(bottom: 0),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  if (widget.homeHeader case final header?)
                    header
                  else ...[
                    Row(
                      children: [
                        if (context.isMedium) ...[
                          const WatchMark(size: 36),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: Text(
                            context.soulNight ? 'Explore' : 'Discover',
                            style: t.h1,
                          ),
                        ),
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
                      WtSearchField(
                        controller: _search,
                        onChanged: _searchVideos,
                      ),
                    ],
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final filter in ['All', 'Live'])
                          LivingControl(
                            selected: _filter == filter,
                            child: WtChip(
                              label: filter,
                              icon: filter == 'Live'
                                  ? Icons.sensors_rounded
                                  : null,
                              selected: _filter == filter,
                              onTap: () => setState(() => _filter = filter),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 22),
                  ],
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
                          : widget.homeHeader != null
                          ? 'One more rabbit hole'
                          : 'Popular on Soul Watch',
                    ),
                  const SizedBox(height: 12),
                  if (videos.isEmpty &&
                      !feed.pending &&
                      !feed.failed &&
                      !feed.hasMore)
                    EmptyState(
                      compact: true,
                      icon: Icons.search_off_rounded,
                      title: 'No results',
                      message: _query.isEmpty
                          ? 'No videos available right now.'
                          : 'Nothing matched “$_query”.',
                    ),
                ]),
              ),
            ),
            if (videos.isNotEmpty)
              SliverPadding(
                padding: insets.copyWith(top: 0, bottom: 0),
                sliver: _videoGrid(videos),
              ),
            SliverToBoxAdapter(
              child:
                  context.appearance?.living == true &&
                      feed.pending &&
                      feed.items.isEmpty
                  ? const LivingSkeleton()
                  : LivingControl(
                      enabled: !feed.pending && (feed.failed || feed.hasMore),
                      child: FeedFooter(feed),
                    ),
            ),
            if (rooms.isNotEmpty || state.resolver == null)
              SliverPadding(
                padding: insets.copyWith(top: 0),
                sliver: SliverList.list(
                  children: [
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
                        children: [
                          for (final (index, room) in rooms.indexed)
                            SizedBox(
                              width: compact ? double.infinity : 300,
                              child: LivingCard(
                                index: index,
                                interactive: true,
                                child: RoomCard(
                                  room: room,
                                  onJoin: () => openRoom(context, room),
                                ),
                              ),
                            ),
                        ],
                      ),
                    const SizedBox(height: Spacing.s10),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _videoGrid(List<VideoItem> videos) {
    return SliverLayoutBuilder(
      builder: (context, c) {
        final cols = c.crossAxisExtent > 1100
            ? 4
            : (c.crossAxisExtent > 720
                  ? 3
                  : c.crossAxisExtent > 480
                  ? 2
                  : 1);
        final width = (c.crossAxisExtent - (cols - 1) * Spacing.s4) / cols;
        final featured = _query.isEmpty && !context.soulNight ? 1 : 0;
        return SliverList.builder(
          itemCount: featured + (videos.length - featured + cols - 1) ~/ cols,
          itemBuilder: (context, row) {
            final start = featured + (row - featured) * cols;
            return Padding(
              padding: const EdgeInsets.only(bottom: Spacing.s5),
              child: row < featured
                  ? LivingCard(
                      interactive: true,
                      key: ValueKey(videos.first),
                      child: VideoCard(
                        video: videos.first,
                        featured: true,
                        onStart: () => _startFromVideo(videos.first),
                      ),
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (
                          var index = start;
                          index < start + cols && index < videos.length;
                          index++
                        ) ...[
                          if (index != start) const SizedBox(width: Spacing.s4),
                          LivingCard(
                            index: index,
                            interactive: true,
                            key: ValueKey(videos[index]),
                            child: VideoCard(
                              width: width,
                              video: videos[index],
                              inline: cols == 1,
                              onStart: () => _startFromVideo(videos[index]),
                            ),
                          ),
                        ],
                      ],
                    ),
            );
          },
        );
      },
    );
  }
}
