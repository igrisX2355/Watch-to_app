import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/text_styles.dart';
import '../theme/tokens.dart';
import '../widgets/avatar.dart';
import '../widgets/chat_panel.dart';
import '../widgets/people_panel.dart';
import '../widgets/voice_panel.dart';
import '../widgets/room_search_sheet.dart';
import '../widgets/misc.dart';
import 'celebrations.dart';
import 'sky.dart';
import 'souls.dart';

class SocialCinema extends StatelessWidget {
  const SocialCinema({
    super.key,
    required this.room,
    required this.player,
    required this.more,
    required this.invite,
    required this.theatre,
    required this.toggleTheatre,
    required this.draft,
    required this.tab,
    required this.select,
  });
  final Room room;
  final Widget player, more;
  final VoidCallback invite, toggleTheatre;
  final bool theatre;
  final ChatDraft draft;
  final int tab;
  final ValueChanged<int> select;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final type = context.type;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final online = state.connection == ConnectionStatus.connected;
    return LayoutBuilder(
      builder: (context, bounds) {
        final wide =
            bounds.maxWidth >= 900 ||
            bounds.maxWidth >= 590 && bounds.maxWidth > bounds.maxHeight;
        final small = bounds.maxHeight < 480;
        final stage = ClipRRect(
          borderRadius: BorderRadius.circular(wide ? 22 : 14),
          child: player,
        );
        final dock = _SocialDock(
          room: room,
          draft: draft,
          keyboard: keyboard,
          tab: tab,
          select: select,
        );
        final hide = wide && theatre;
        return Column(
          children: [
            if (!keyboard)
              Row(
                children: [
                  const BackButton(),
                  Expanded(
                    child: Text(
                      room.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.h3,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Invite',
                    onPressed: invite,
                    icon: const Icon(Icons.person_add_alt_rounded),
                  ),
                  if (wide)
                    IconButton(
                      tooltip: 'Theatre',
                      onPressed: toggleTheatre,
                      icon: Icon(
                        hide
                            ? Icons.view_sidebar_outlined
                            : Icons.crop_landscape,
                      ),
                    ),
                  more,
                ],
              ),
            if (!online)
              Text(
                switch (state.connection) {
                  ConnectionStatus.reconnecting => 'Reconnecting…',
                  ConnectionStatus.connecting => 'Connecting…',
                  _ => 'You’re offline',
                },
                style: type.label.copyWith(
                  color: context.palette.signalWarning,
                ),
              ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: wide ? 12 : 5),
                child: Flex(
                  direction: wide ? Axis.horizontal : Axis.vertical,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (wide)
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: stage),
                            if (!small)
                              Padding(
                                padding: const EdgeInsets.all(14),
                                child: Text(
                                  room.video.title,
                                  style: type.h3,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                        ),
                      )
                    else
                      SizedBox(
                        height: math.min(
                          bounds.maxWidth * 9 / 16,
                          bounds.maxHeight * (keyboard ? .28 : .37),
                        ),
                        child: stage,
                      ),
                    if (wide && !hide) const SizedBox(width: 12),
                    if (!hide)
                      wide
                          ? SizedBox(
                              width: (bounds.maxWidth * .33).clamp(272, 440),
                              child: dock,
                            )
                          : Expanded(child: dock),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SocialDock extends StatelessWidget {
  const _SocialDock({
    required this.room,
    required this.draft,
    required this.keyboard,
    required this.tab,
    required this.select,
  });
  final Room room;
  final ChatDraft draft;
  final bool keyboard;
  final int tab;
  final ValueChanged<int> select;
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final mic = app.self?.voiceState == VoiceState.live;
    final colors = context.palette;
    const tabs = ['Chat', 'People', 'Voice', 'Queue'];
    return LayoutBuilder(
      builder: (context, bounds) {
        final compact = bounds.maxHeight < 320;
        return Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: colors.borderStrong),
            gradient: colors.sheen(colors.glassThin),
          ),
          child: ChatLight(
            room: room,
            buffering: app.buffering,
            child: SoulEffectCoordinator(
              room: room,
              child: Column(
                children: [
                  if (!keyboard && !compact)
                    Row(
                      children: [
                        const SizedBox(width: 10),
                        Expanded(
                          child: SizedBox(
                            height: 48,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: room.participants.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 5),
                              itemBuilder: (_, index) {
                                final member = room.participants[index];
                                return Center(
                                  child: SoulAnchor(
                                    actor: member.id,
                                    strip: true,
                                    child: Tooltip(
                                      message: member.name,
                                      child: WtAvatar(
                                        seed: member.avatarSeed,
                                        name: member.name,
                                        size: 32,
                                        speaking: member.speaking,
                                        isHost: member.isHost,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Search & play',
                          onPressed: () => showRoomSearch(context),
                          icon: const Icon(Icons.search),
                        ),
                        IconButton(
                          tooltip: mic ? 'Mute' : 'Unmute',
                          onPressed:
                              app.self?.blocked == true || !room.allowVoice
                              ? null
                              : app.toggleSelfMute,
                          icon: Icon(
                            mic ? Icons.mic : Icons.mic_off_outlined,
                            color: mic
                                ? colors.signalSync
                                : colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  if (!keyboard && bounds.maxHeight >= 164)
                    Row(
                      children: [
                        for (final (index, label) in tabs.indexed)
                          Expanded(
                            child: Semantics(
                              selected: tab == index,
                              child: _DockTab(
                                label: index == 0 && room.unread > 0 && tab != 0
                                    ? 'Chat · ${room.unread}' : label,
                                icon: const [Icons.chat_bubble_outline_rounded,
                                  Icons.people_outline_rounded,
                                  Icons.graphic_eq_rounded,
                                  Icons.playlist_play_rounded][index],
                                selected: index == tab,
                                onTap: () => select(index),
                              ),
                            ),
                          ),
                      ],
                    ),
                  Expanded(
                    child: switch (tab) {
                      1 => PeoplePanel(room: room, embedded: compact),
                      2 => VoicePanel(room: room, embedded: true),
                      3 => _Timeline(room),
                      _ => ChatPanel(room: room, embedded: true, draft: draft),
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DockTab extends StatefulWidget {
  const _DockTab({required this.label, required this.icon,
    required this.selected, required this.onTap});
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  @override
  State<_DockTab> createState() => _DockTabState();
}

class _DockTabState extends State<_DockTab> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.palette;
    final accent = widget.selected ? colors.accentStrong : colors.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
      child: AnimatedScale(
        scale: _pressed ? .95 : 1,
        duration: context.motion(const Duration(milliseconds: 120)),
        child: AnimatedContainer(
          duration: context.motion(const Duration(milliseconds: 180)),
          height: 40,
          decoration: BoxDecoration(
            color: widget.selected ? colors.accentSoft
                : _hovered ? colors.glassThin : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: widget.selected
                ? colors.accentBase.withValues(alpha: .4) : Colors.transparent),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: widget.onTap,
              onHighlightChanged: (value) => setState(() => _pressed = value),
              onHover: (value) => setState(() => _hovered = value),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(widget.icon, color: accent, size: 16),
                    const SizedBox(width: 5),
                    Flexible(child: FittedBox(fit: BoxFit.scaleDown,
                      child: Text(widget.label,
                        style: context.type.label.copyWith(color: accent)))),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline(this.room);
  final Room room;
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Material(
      type: MaterialType.transparency,
      child: ListView(
        padding: const EdgeInsets.all(10),
        children: [
          Text(
            'NOW PLAYING',
            style: context.type.overline.copyWith(
              color: context.palette.signalInfo,
            ),
          ),
          Text(room.video.title, style: context.type.title),
          Wrap(
            children: [
              TextButton.icon(
                onPressed: () => showRoomSearch(context),
                icon: const Icon(Icons.add),
                label: const Text('Search & play'),
              ),
              if (state.isHost && room.queue.isNotEmpty)
                TextButton(
                  onPressed: state.playNext,
                  child: const Text('Skip to next'),
                ),
            ],
          ),
          if (room.queue.isEmpty)
            const Center(child: Momo(size: 70, mood: Mood.sleepy)),
          if (room.queue.isEmpty) const Center(child: Text('Queue is empty.')),
          for (final (index, video) in room.queue.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: SizedBox(
                width: 58,
                height: 42,
                child: PosterArt(
                  seed: video.posterSeed,
                  thumbnail: video.thumbnail,
                ),
              ),
              title: Text(
                '${index + 1}  ${video.title}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: state.isHost
                  ? () => state.changeVideo(video, play: true)
                  : null,
              trailing: state.isHost
                  ? IconButton(
                      tooltip: 'Remove from queue',
                      onPressed: () => state.removeQueuedVideo(video),
                      icon: const Icon(Icons.close),
                    )
                  : null,
            ),
        ],
      ),
    );
  }
}
