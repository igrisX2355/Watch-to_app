import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../routing/nav.dart';
import '../state/app_state.dart';
import 'appearance.dart';
import 'living_motion.dart';
import 'living_stage.dart';
import 'living_surfaces.dart';
import 'nightscape_world.dart';
import 'obsidian.dart';
import 'prism_presence.dart';
import 'prism_widgets.dart';
import 'v2_tokens.dart';

class NightscapeHero extends StatelessWidget {
  const NightscapeHero({super.key, this.settings = false});
  final bool settings;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final wide = bounds.maxWidth > 610;
      final diameter = (bounds.maxWidth * .55).clamp(106.0, 310.0);
      return Stack(
        alignment: Alignment.centerLeft,
        children: [
          Positioned(
            right: wide ? 12 : -diameter * .14,
            child: SizedBox.square(
              dimension: diameter,
              child: const ObsidianOrbit(),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(right: diameter * (wide ? .96 : .58)),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: diameter),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    settings ? 'APPEARANCE & COMFORT' : 'SOUL NIGHTSCAPE',
                    style: const TextStyle(
                      color: Midnight.frost,
                      letterSpacing: 1.8,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 14),
                  LivingEntry(
                    index: 1,
                    child: Semantics(
                      header: true,
                      child: Text(
                        settings
                            ? 'Make room for you.'
                            : 'Stay a little closer.',
                        style: TextStyle(
                          fontFamily: 'serif',
                          fontFamilyFallback: const [
                            'Georgia',
                            'Times New Roman',
                          ],
                          fontStyle: FontStyle.italic,
                          fontSize: (bounds.maxWidth * .112).clamp(30.0, 64.0),
                          height: 1.06,
                          color: Midnight.ink,
                          shadows: const [
                            Shadow(blurRadius: 9, color: Midnight.black),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    settings
                        ? 'Your room. Your atmosphere.'
                        : 'A place for your people after dark.',
                    style: const TextStyle(color: Midnight.muted, fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

class NightscapeLobby extends StatelessWidget {
  const NightscapeLobby({
    super.key,
    required this.onProfile,
    required this.onRooms,
    required this.onDiscover,
    required this.onJoin,
    required this.onCreate,
  });
  final VoidCallback onProfile, onRooms, onDiscover, onJoin, onCreate;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final rooms = state.rooms.take(3).toList();
    for (final room in state.publicRooms) {
      if (rooms.length == 3) break;
      if (!rooms.any((other) => other.id == room.id)) rooms.add(room);
    }
    final visitors = <String, (Participant, bool)>{};
    for (final room in rooms) {
      for (final person in room.participants) {
        if (!person.isYou && person.online) {
          visitors.putIfAbsent(
            person.id,
            () => (person, livingSpeaker(room, person)),
          );
        }
      }
    }
    final search = LivingControl(
      card: true,
      child: PrismPane(
        frosted: true,
        padding: EdgeInsets.zero,
        child: ListTile(
          leading: const Icon(Icons.search_rounded, color: Midnight.frost),
          title: const Text(
            'Search YouTube videos or paste a link',
            style: TextStyle(fontSize: 14, color: Midnight.muted),
          ),
          trailing: const Icon(Icons.north_east_rounded, size: 16),
          onTap: onDiscover,
        ),
      ),
    );
    final actions = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, bounds) {
            final count = math.min(
              visitors.length,
              bounds.maxWidth < 230 ? 1 : 3,
            );
            final direction = Directionality.of(context);
            return LivingPaint(
              painter: (clock) => _StarLink(clock, count, direction),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Row(
                  children: [
                    if (visitors.isEmpty)
                      const NightscapeSoul(identity: 'remy', size: 38),
                    for (final (person, speaking) in visitors.values.take(
                      count,
                    ))
                      VoiceMeterRegion(
                        enabled: speaking,
                        builder: (context) => NightscapeSoul(
                          identity: person.avatarSeed,
                          size: 30,
                          speaking: speaking,
                          level: speaking ? person.level : 0,
                        ),
                      ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        visitors.isEmpty
                            ? 'Your seat is saved.'
                            : '${visitors.length} here in your rooms',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    SizedBox.square(
                      dimension: _StarLink.targetSize,
                      child: LivingControl(
                        child: IconButton(
                          tooltip: 'Open rooms',
                          icon: const Icon(
                            Icons.groups_rounded,
                            color: Midnight.frost,
                          ),
                          onPressed: onRooms,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceEvenly,
          children: [
            PrismAction(
              label: 'Create a room',
              icon: Icons.add_rounded,
              onPressed: onCreate,
            ),
            PrismAction(label: 'Join with code', onPressed: onJoin),
          ],
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'WATCHTO',
                style: TextStyle(
                  letterSpacing: 2.4,
                  fontSize: 20,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const LivingQualityMenu(),
            LivingControl(
              child: IconButton(
                tooltip: 'Profile & preferences',
                onPressed: onProfile,
                icon: HeroMode(
                  enabled: !context.prismStill,
                  child: Hero(
                    tag: 'living-profile',
                    child: PrismAvatar(
                      name: state.user?.name ?? 'You',
                      seed: state.user?.avatarSeed ?? 'you',
                      size: 38,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, bounds) => bounds.maxWidth < 860
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const NightscapeHero(),
                    const SizedBox(height: 15),
                    search,
                    actions,
                  ],
                )
              : Row(
                  children: [
                    const Expanded(flex: 3, child: NightscapeHero()),
                    const SizedBox(width: 24),
                    Expanded(
                      flex: 2,
                      child: LivingEntry(
                        index: 2,
                        child: PrismPane(
                          child: Column(children: [search, actions]),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 24),
        LivingEntry(
          index: 3,
          child: PrismPane(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'YOUR ROOMS',
                        style: TextStyle(fontSize: 15, letterSpacing: 1.4),
                      ),
                    ),
                    LivingControl(
                      child: TextButton.icon(
                        onPressed: onRooms,
                        icon: const Icon(Icons.north_east_rounded, size: 15),
                        label: const Text('See all'),
                      ),
                    ),
                  ],
                ),
                if (rooms.isEmpty && state.homeLoading)
                  const LivingSkeleton(label: 'Loading rooms')
                else if (rooms.isEmpty)
                  const Text('Create a room or join your people with a code.')
                else
                  LayoutBuilder(
                    builder: (context, bounds) {
                      final columns = bounds.maxWidth < 270
                          ? 1
                          : bounds.maxWidth < 660
                          ? 2
                          : 3;
                      return Wrap(
                        runSpacing: 12,
                        spacing: 12,
                        children: [
                          for (final (index, room)
                              in rooms.take(columns).indexed)
                            SizedBox(
                              width: (bounds.maxWidth + 12) / columns - 12,
                              child: LivingEntry(
                                index: 4 + index,
                                child: _RoomWindow(room),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }
}

class _RoomWindow extends StatelessWidget {
  const _RoomWindow(this.room);
  final Room room;

  @override
  Widget build(BuildContext context) => LivingControl(
    card: true,
    child: Material(
      color: const Color(0x8803050e),
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openRoom(context, room),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 92,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const TickerMode(enabled: false, child: NightscapeWorld()),
                  Align(
                    alignment: Alignment.center,
                    child: NightscapeSoul(
                      identity: room.id,
                      size: 48,
                      excited: room.playing,
                    ),
                  ),
                  Positioned(
                    right: 10,
                    bottom: 6,
                    child: Text(
                      '${room.participants.length} here',
                      style: const TextStyle(fontSize: 12, color: Midnight.ink),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                room.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Midnight.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _StarLink extends CustomPainter {
  static const targetSize = 48.0;
  _StarLink(this.clock, this.visitors, this.direction) : super(repaint: clock);
  final LivingClock? clock;
  final int visitors;
  final TextDirection direction;
  final _line = Paint()..strokeWidth = .8;

  @override
  void paint(Canvas canvas, Size size) {
    final time = clock?.seconds ?? 0;
    final shift = (clock?.light.dx ?? 0) * .025;
    if (direction == TextDirection.rtl) {
      canvas.save();
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final last = visitors == 0 ? 19.0 : visitors * 30.0 - 15;
    final target = Offset(size.width - targetSize / 2, size.height / 2);
    final span = target.dx - last;
    final nodes = [
      if (visitors == 0) Offset(19, size.height / 2),
      for (var index = 0; index < visitors; index++)
        Offset(15 + index * 30, size.height / 2),
      Offset(last + span * (.05 + shift), size.height - 9),
      Offset(last + span * .5, size.height - 14),
      Offset(last + span * (.95 + shift), size.height - 7),
      target,
    ];
    for (var index = 1; index < nodes.length; index++) {
      final start = nodes[index - 1], end = nodes[index];
      canvas.drawLine(
        start,
        end,
        _line
          ..shader = null
          ..color = Midnight.rim,
      );
      final radius = 6 + 3 * math.sin(time * 2 + index);
      _line.shader = ui.Gradient.radial(
        end,
        radius,
        const [Midnight.frost, Color(0x669075ff), Color(0x009075ff)],
        const [0, .35, 1],
      );
      canvas.drawCircle(end, radius, _line..color = Colors.white);
      final phase = (time * .68) % (nodes.length - 1) - index + 1;
      if (phase >= 0 && phase < 1) {
        canvas.drawCircle(
          Offset.lerp(start, end, phase)!,
          1.5,
          _line
            ..shader = null
            ..color = Midnight.ink,
        );
      }
    }
    if (direction == TextDirection.rtl) canvas.restore();
  }

  @override
  bool shouldRepaint(_StarLink old) =>
      old.clock != clock ||
      old.visitors != visitors ||
      old.direction != direction;
}
