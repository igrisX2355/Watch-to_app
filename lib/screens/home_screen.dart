import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/text_styles.dart';
import '../widgets/glass_surface.dart';
import '../widgets/buttons.dart';
import '../widgets/cards.dart';
import '../widgets/misc.dart';
import '../widgets/search_aw.dart';
import '../widgets/wordmark.dart';
import '../state/app_state.dart';
import '../routing/nav.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onCreate, required this.onJoin});
  final VoidCallback onCreate;
  final VoidCallback onJoin;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => AppScope.of(context).loadHome(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = context.palette;
    final t = context.type;
    final compact = context.isMedium;
    final rooms = state.rooms;
    final live = state.publicRooms;

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: context.pageInsets,
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Row(
                children: [
                  if (compact) ...[
                    const WatchMark(size: 34),
                    const SizedBox(width: 10),
                  ],
                  Expanded(child: Text('Rooms', style: t.h1)),
                  if (!compact)
                    const SizedBox(width: 280, child: SearchAnchorBox()),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                'Good evening, ${state.user?.name ?? 'friend'}',
                style: t.h3,
              ),
              const SizedBox(height: 4),
              Text(
                'Pick up where you left off, or start something new.',
                style: t.body.copyWith(color: p.textSecondary),
              ),
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Row(
                    children: [
                      Expanded(
                        child: WtButton(
                          label: 'Join',
                          expand: true,
                          icon: Icons.login_rounded,
                          variant: WtButtonVariant.secondary,
                          onPressed: widget.onJoin,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: WtButton(
                          label: 'Create',
                          expand: true,
                          icon: Icons.add_rounded,
                          onPressed: widget.onCreate,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 32),
              if (state.homeLoading)
                _loading(p)
              else if (rooms.isEmpty)
                _noRooms(p, t)
              else ...[
                SectionHeader(title: 'Continue watching'),
                const SizedBox(height: Spacing.s4),
                ContinueCard(
                  room: rooms.first,
                  onJoin: () => openRoom(context, rooms.first),
                ),
                const SizedBox(height: Spacing.s8),
                SectionHeader(
                  title: 'Your rooms',
                  actionLabel: 'See all',
                  onAction: () {},
                ),
                const SizedBox(height: Spacing.s2),
                Row(
                  children: [
                    Icon(
                      Icons.cloud_done_rounded,
                      size: 13,
                      color: p.textTertiary,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        'Rooms stay on the server for up to 15 min after everyone leaves.',
                        style: t.caption.copyWith(color: p.textTertiary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Spacing.s4),
                SizedBox(
                  height: 184 + MediaQuery.textScalerOf(context).scale(76),
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: rooms.length + 1,
                    separatorBuilder: (_, _) =>
                        const SizedBox(width: Spacing.s4),
                    itemBuilder: (context, i) {
                      if (i == rooms.length) return _newRoomTile(p, t);
                      return RoomCard(
                        room: rooms[i],
                        width: 276,
                        onJoin: () => openRoom(context, rooms[i]),
                      );
                    },
                  ),
                ),
                const SizedBox(height: Spacing.s8),
                SectionHeader(
                  title: 'Live now',
                  actionLabel: 'Discover',
                  onAction: () {},
                ),
                const SizedBox(height: Spacing.s4),
                _liveGrid(context, live, p),
              ],
              const SizedBox(height: Spacing.s10),
            ]),
          ),
        ),
      ],
    );
  }

  Widget _liveGrid(BuildContext context, List live, WatchtoPalette p) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth > 1100
            ? 4
            : (constraints.maxWidth > 820
                  ? 3
                  : constraints.maxWidth > 540
                  ? 2
                  : 1);
        final width = (constraints.maxWidth - (cols - 1) * Spacing.s4) / cols;
        return Wrap(
          spacing: Spacing.s4,
          runSpacing: Spacing.s5,
          children: live
              .map<Widget>(
                (room) => SizedBox(
                  width: width,
                  child: RoomCard(
                    room: room,
                    onJoin: () => openRoom(context, room),
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _loading(WatchtoPalette p) {
    return Column(
      children: [
        const Skeleton(width: double.infinity, height: 140, radius: Radii.lg),
        const SizedBox(height: Spacing.s5),
        Row(
          children: List.generate(3, (i) {
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: i < 2 ? Spacing.s4 : 0),
                child: const Skeleton(height: 220, radius: Radii.lg),
              ),
            );
          }),
        ),
      ],
    );
  }

  Widget _noRooms(WatchtoPalette p, WtType t) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.s7),
      child: EmptyState(
        icon: Icons.movie_filter_rounded,
        title: 'Start your first party',
        message:
            'Paste a YouTube link, invite friends, and watch in perfect sync.',
        actionLabel: 'Create a room',
        onAction: widget.onCreate,
      ),
    );
  }

  Widget _newRoomTile(WatchtoPalette p, WtType t) {
    return SizedBox(
      width: 276,
      child: GlassSurface(
        tier: GlassTier.thin,
        radius: BorderRadius.circular(Radii.lg),
        onTap: widget.onCreate,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: p.accentSoft,
              ),
              child: Icon(Icons.add_rounded, color: p.accentStrong),
            ),
            const SizedBox(height: Spacing.s3),
            Text('New room', style: t.title),
            Text('Start from a link', style: t.caption),
          ],
        ),
      ),
    );
  }
}
