import 'package:flutter/material.dart';

import '../models/models.dart';
import '../routing/nav.dart';
import '../state/app_state.dart';
import 'prism_widgets.dart';
import 'living_motion.dart';
import 'living_surfaces.dart';
import 'appearance.dart';
import 'v2_tokens.dart';

class PrismDock extends StatelessWidget {
  const PrismDock({
    super.key,
    required this.index,
    required this.rail,
    required this.onSelect,
    this.focusNodes,
  });
  final int index;
  final bool rail;
  final ValueChanged<int> onSelect;
  final List<FocusNode>? focusNodes;

  @override
  Widget build(BuildContext context) => PrismPane(
    frosted: ModalRoute.isCurrentOf(context) != false,
    padding: const EdgeInsets.all(6),
    child: LivingIndicator(
      index: index,
      count: context.nightscape ? 4 : 3,
      rail: rail,
      child: Flex(
        direction: rail ? Axis.vertical : Axis.horizontal,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (slot, label)
              in (context.nightscape
                      ? ['Home', 'Discover', 'Rooms', 'Settings']
                      : ['Explore', 'Rooms', 'Style'])
                  .indexed)
            Flexible(
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: PrismAction(
                  focusNode: focusNodes?[slot],
                  label: label,
                  destination: context.nightscape
                      ? const [0, 3, 1, 2][slot]
                      : slot,
                  selected: slot == index,
                  onPressed: () => onSelect(slot),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class PrismHero extends StatelessWidget {
  const PrismHero({super.key, this.settings = false, this.intro});
  final bool settings;
  final ValueNotifier<bool>? intro;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final wide = bounds.maxWidth >= 640;
      final title = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _eyebrow(settings ? 'APPEARANCE / PRISM GLASS' : 'PRISM / 01'),
          const SizedBox(height: 20),
          for (final line
              in settings ? ['MAKE IT', 'YOURS.'] : ['GOOD', 'TOGETHER.'])
            Semantics(
              header: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  line,
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(
                    color: PrismTokens.ink,
                    fontSize: 104,
                    fontWeight: FontWeight.w900,
                    height: .95,
                    letterSpacing: -5,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 24),
          Text(
            settings
                ? 'A different light.\nStill your soul.'
                : 'A room for every\nshade of you.',
            style: const TextStyle(
              color: PrismTokens.ink,
              fontSize: 23,
              fontWeight: FontWeight.w700,
              height: 1.3,
            ),
          ),
          if (!settings) ...[
            const SizedBox(height: 18),
            _eyebrow('COME AS YOU ARE'),
          ],
        ],
      );
      final heading = intro == null
          ? title
          : ValueListenableBuilder<bool>(
              valueListenable: intro!,
              child: PrismReveal(child: title),
              builder: (context, enabled, child) =>
                  TickerMode(enabled: enabled, child: child!),
            );
      final artHeight = bounds.maxWidth * .82;
      final artSpace =
          artHeight *
          (MediaQuery.textScalerOf(context).scale(16) > 22 ? .85 : .35);
      return wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: heading),
                const SizedBox(width: 16),
                const Expanded(
                  child: AspectRatio(aspectRatio: 1, child: PrismSculpture()),
                ),
              ],
            )
          : Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  right: 0,
                  bottom: -(artHeight - artSpace) / 2,
                  width: bounds.maxWidth * .86,
                  height: artHeight,
                  child: const PrismSculpture(),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    heading,
                    SizedBox(height: artSpace),
                  ],
                ),
              ],
            );
    },
  );
}

Widget _eyebrow(String text) => Text(
  text,
  style: const TextStyle(
    color: PrismTokens.ink,
    fontSize: 12,
    fontFamily: 'monospace',
    letterSpacing: .7,
    fontWeight: FontWeight.w500,
  ),
);

class PrismLobby extends StatefulWidget {
  const PrismLobby({
    super.key,
    required this.onCreate,
    required this.onJoin,
    required this.onExplore,
    required this.onProfile,
  });
  final VoidCallback onCreate, onJoin, onExplore, onProfile;
  @override
  State<PrismLobby> createState() => _PrismLobbyState();
}

class _PrismLobbyState extends State<PrismLobby> {
  final _scroll = ScrollController();
  final _intro = ValueNotifier(true);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_stopIntroOnScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.of(context).loadHome();
    });
  }

  void _stopIntroOnScroll() {
    _intro.value = _scroll.offset <= 0;
  }

  @override
  void dispose() {
    _scroll.dispose();
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final rooms = state.rooms;
    final public = state.publicRooms
        .where((room) => !rooms.any((own) => own.id == room.id))
        .take(3)
        .toList();
    return SingleChildScrollView(
      controller: _scroll,
      key: const PageStorageKey('prism-lobby'),
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 30),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: PrismTokens.maxContentWidth,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.diamond_outlined, size: 30),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'soul',
                      style: TextStyle(
                        fontSize: 30,
                        color: PrismTokens.ink,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const LivingQualityMenu(),
                  LivingControl(
                    child: IconButton(
                      tooltip: 'Profile & preferences',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: widget.onProfile,
                      icon: HeroMode(
                        enabled: !context.prismStill,
                        child: Hero(
                          tag: 'living-profile',
                          child: PrismAvatar(
                            name: state.user?.name ?? 'You',
                            seed: state.user?.avatarSeed ?? '',
                            size: 36,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              PrismHero(intro: _intro),
              LivingEntry(
                index: 1,
                child: Stack(
                  fit: StackFit.passthrough,
                  children: [
                    const Positioned(
                      top: 0,
                      left: 22,
                      right: 0,
                      bottom: 22,
                      child: PrismPane(cut: true, child: SizedBox.shrink()),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 22, right: 18),
                      child: PrismPane(
                        frosted: true,
                        cut: true,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _eyebrow('YOUR PEOPLE, IN GOOD LIGHT'),
                            const SizedBox(height: 12),
                            Text(
                              rooms.isEmpty
                                  ? 'Your next good evening'
                                  : rooms.first.name,
                              style: const TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                                color: PrismTokens.ink,
                                height: 1.15,
                              ),
                            ),
                            const SizedBox(height: 18),
                            if (state.homeLoading)
                              const Column(
                                children: [
                                  Text('Finding your rooms…'),
                                  LivingSkeleton(label: 'Loading rooms'),
                                ],
                              )
                            else if (rooms.isEmpty)
                              const Text(
                                'A little space for your people. Create a room, or join with a code.',
                              )
                            else ...[
                              Wrap(
                                spacing: 0,
                                runSpacing: 10,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  for (final person
                                      in rooms.first.participants.take(3))
                                    PrismAvatar(
                                      name: person.name,
                                      seed: person.avatarSeed,
                                      size: 36,
                                    ),
                                  Padding(
                                    padding: const EdgeInsets.only(left: 10),
                                    child: Text(
                                      '${rooms.first.participants.length} here · '
                                      '${rooms.first.isPublic ? 'Open room' : 'Private room'}',
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 18),
                              PrismAction(
                                label: 'Enter room',
                                primary: true,
                                icon: Icons.arrow_forward,
                                onPressed: () => openRoom(context, rooms.first),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              LayoutBuilder(
                builder: (context, bounds) {
                  final stacked =
                      bounds.maxWidth < 380 ||
                      MediaQuery.textScalerOf(context).scale(16) > 22;
                  final actions = [
                    PrismAction(
                      label: 'Create a room',
                      icon: Icons.add,
                      onPressed: widget.onCreate,
                    ),
                    PrismAction(
                      label: 'Join with code',
                      icon: Icons.arrow_forward,
                      onPressed: widget.onJoin,
                    ),
                  ];
                  return stacked
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            actions.first,
                            const SizedBox(height: 12),
                            actions.last,
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(child: actions.first),
                            const SizedBox(width: 12),
                            Expanded(child: actions.last),
                          ],
                        );
                },
              ),
              const SizedBox(height: 24),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _eyebrow('FIND YOUR FREQUENCY'),
                  PrismAction(label: 'Discover', onPressed: widget.onExplore),
                ],
              ),
              const SizedBox(height: 16),
              if (public.isEmpty)
                PrismPane(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Room for something new',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text('Explore rooms or find your next watch.'),
                      const SizedBox(height: 12),
                      PrismAction(
                        label: 'Browse rooms',
                        onPressed: widget.onExplore,
                      ),
                    ],
                  ),
                )
              else
                for (final (index, room) in public.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: LivingEntry(
                      index: index + 1,
                      child: PrismRoomTile(room: room),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class PrismRoomTile extends StatelessWidget {
  const PrismRoomTile({super.key, required this.room});
  final Room room;
  @override
  Widget build(BuildContext context) => LivingControl(
    card: true,
    child: PrismPane(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        minVerticalPadding: 12,
        leading: PrismAvatar(name: room.name, seed: room.id),
        title: Text(
          room.name,
          style: TextStyle(
            color: context.glassInk,
            fontWeight: FontWeight.w700,
            fontSize: 19,
          ),
        ),
        subtitle: Text(
          '${room.isPublic ? 'Open room' : 'Private room'} · '
          '${room.participants.length} here',
          style: TextStyle(color: context.glassMuted),
        ),
        trailing: Icon(Icons.arrow_forward, color: context.glassInk),
        onTap: () => openRoom(context, room),
      ),
    ),
  );
}

class PrismRooms extends StatelessWidget {
  const PrismRooms({
    super.key,
    required this.onCreate,
    required this.onJoin,
    required this.onDiscover,
  });
  final VoidCallback onCreate, onJoin, onDiscover;
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final rooms = [
      ...state.rooms,
      ...state.publicRooms.where(
        (room) => !state.rooms.any((own) => own.id == room.id),
      ),
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: PrismTokens.maxContentWidth,
        ),
        child: ListView.builder(
          key: const PageStorageKey('prism-rooms'),
          padding: const EdgeInsets.all(22),
          itemCount: rooms.length + 1,
          itemBuilder: (context, index) => index == 0
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (context.nightscape)
                      const Text(
                        'YOUR ROOMS',
                        style: TextStyle(
                          letterSpacing: 2,
                          color: Midnight.frost,
                        ),
                      )
                    else
                      _eyebrow('YOUR ROOMS'),
                    const SizedBox(height: 12),
                    Text(
                      'Find your people.',
                      style: TextStyle(
                        color: context.glassInk,
                        fontWeight: FontWeight.w900,
                        fontSize: 36,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        PrismAction(
                          label: 'Create a room',
                          onPressed: onCreate,
                          primary: true,
                        ),
                        PrismAction(label: 'Join with code', onPressed: onJoin),
                        PrismAction(
                          label: 'Discover videos',
                          onPressed: onDiscover,
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    if (state.homeLoading)
                      const Column(
                        children: [
                          Text('Finding your rooms…'),
                          LivingSkeleton(label: 'Loading rooms'),
                        ],
                      )
                    else if (rooms.isEmpty)
                      const PrismPane(
                        child: Text(
                          'No rooms yet. Create a room or join your people with a code.',
                        ),
                      ),
                  ],
                )
              : Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: LivingEntry(
                    index: index,
                    child: PrismRoomTile(room: rooms[index - 1]),
                  ),
                ),
        ),
      ),
    );
  }
}
