import 'package:flutter/material.dart';

import '../models/models.dart';
import '../routing/nav.dart';
import '../routing/routes.dart';
import '../screens/room_screen.dart';
import '../state/app_state.dart';
import '../theme/text_styles.dart';
import '../theme/tokens.dart';
import '../widgets/cards.dart';
import '../widgets/wordmark.dart';
import '../widgets/glass_surface.dart';
import '../widgets/video_feed_view.dart';
import 'souls.dart';

export 'prism_lobby.dart';

class NightDock extends StatelessWidget {
  const NightDock({
    super.key,
    required this.index,
    required this.rail,
    required this.onSelect,
  });
  final int index;
  final bool rail;
  final ValueChanged<int> onSelect;
  @override
  Widget build(BuildContext context) {
    const destinations = [
      (Icons.nightlight_round, 'Lobby'),
      (Icons.travel_explore_rounded, 'Explore'),
      (Icons.person_rounded, 'Profile'),
    ];
    return Center(
      heightFactor: rail ? null : 1,
      child: GlassSurface(
        tier: GlassTier.smoked,
        radius: BorderRadius.circular(32),
        padding: const EdgeInsets.all(5),
        child: Flex(
          direction: rail ? Axis.vertical : Axis.horizontal,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (slot, item) in destinations.indexed)
              Flexible(
                child: Semantics(
                  selected: slot == index,
                  button: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(26),
                    onTap: () => onSelect(slot),
                    child: AnimatedContainer(
                      duration: context.motion(WtMotion.panel),
                      curve: Curves.easeOutCubic,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        gradient: slot == index ? context.palette.action : null,
                      ),
                      width: rail ? 76 : 108,
                      padding: const EdgeInsets.symmetric(
                        vertical: 6,
                        horizontal: 4,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            item.$1,
                            color: slot == index
                                ? Colors.white
                                : context.palette.textSecondary,
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              item.$2,
                              style: context.type.caption.copyWith(
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class CinemaLobby extends StatefulWidget {
  const CinemaLobby({
    super.key,
    required this.onCreate,
    required this.onJoin,
    required this.onExplore,
  });
  final VoidCallback onCreate, onJoin, onExplore;
  @override
  State<CinemaLobby> createState() => _CinemaLobbyState();
}

class _CinemaLobbyState extends State<CinemaLobby> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.of(context).loadHome();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final type = context.type;
    final rooms = state.rooms;
    final public = state.publicRooms
        .where((room) => !rooms.any((own) => own.id == room.id))
        .toList();
    final width = context.isCompact ? 212.0 : 266.0;
    final hour = DateTime.now().hour;
    final greeting = hour < 5
        ? 'Up late'
        : hour < 12
        ? 'Good morning'
        : hour < 18
        ? 'Good afternoon'
        : 'Good evening';
    void play(VideoItem video) {
      state.watchAlone(video);
      Navigator.of(context).push(fadeRoute(const RoomScreen(), stationaryPlayer: true));
    }

    Widget shelf(String title, int count, IndexedWidgetBuilder builder) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 20, bottom: 12),
              child: Text(title, style: type.h3),
            ),
            SizedBox(
              height:
                  width * 9 / 16 + MediaQuery.textScalerOf(context).scale(104),
              child: ListView.separated(
                key: PageStorageKey(title),
                scrollDirection: Axis.horizontal,
                itemCount: count,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: builder,
              ),
            ),
          ],
        );
    Widget videos(String title, List<VideoItem> entries) => shelf(
      title,
      entries.length,
      (_, index) => VideoCard(
        video: entries[index],
        width: width,
        onStart: () => play(entries[index]),
      ),
    );
    Widget parties(String title, List<Room> entries) => shelf(
      title,
      entries.length,
      (_, index) => RoomCard(
        room: entries[index],
        width: width,
        onJoin: () => openRoom(context, entries[index]),
      ),
    );
    return ListenableBuilder(
      listenable: state.feed,
      builder: (context, _) {
        final feed = state.feed;
        final popular = feed.items
            .skip(1)
            .where((item) => !item.isLive)
            .take(12)
            .toList();
        final live = feed.items
            .skip(1)
            .where((item) => item.isLive)
            .take(12)
            .toList();
        return ListView(
          padding: context.pageInsets.copyWith(top: 32),
          children: [
            Row(
              children: [
                const Expanded(child: Align(alignment: Alignment.centerLeft, child: FittedBox(fit: BoxFit.scaleDown, child: Wordmark(size: 24)))),
                IconButton(
                  tooltip: 'Explore videos',
                  onPressed: widget.onExplore,
                  icon: const Icon(Icons.search_rounded),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$greeting, ${state.user?.name ?? 'friend'}',
                        style: type.h3,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        'Who’s watching tonight?',
                        style: type.body.copyWith(
                          color: context.palette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const Momo(size: 72, mood: Mood.wave),
              ],
            ),
            const SizedBox(height: 12),
            if (feed.items.isNotEmpty)
              VideoCard(
                video: feed.items.first,
                featured: true,
                onStart: () => play(feed.items.first),
              )
            else if (feed.pending || feed.failed)
              FeedFooter(feed),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: widget.onCreate,
                  icon: const Icon(Icons.add),
                  label: const Text('Create room'),
                ),
                OutlinedButton.icon(
                  onPressed: widget.onJoin,
                  icon: const Icon(Icons.north_east_rounded),
                  label: const Text('Join room'),
                ),
              ],
            ),
            if (rooms.isNotEmpty) parties('Your rooms', rooms),
            if (public.isNotEmpty) parties('Open rooms', public),
            if (popular.isNotEmpty) videos('Popular tonight', popular),
            if (live.isNotEmpty) videos('Live now', live),
            TextButton.icon(
              onPressed: widget.onExplore,
              icon: const Icon(Icons.travel_explore_rounded),
              label: const Text('Explore all videos'),
            ),
          ],
        );
      },
    );
  }
}
