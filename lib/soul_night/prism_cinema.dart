import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../state/room_updates.dart';
import '../widgets/chat_panel.dart';
import '../widgets/people_panel.dart';
import '../widgets/room_queue_sheet.dart';
import '../widgets/room_search_sheet.dart';
import '../widgets/voice_panel.dart';
import 'living_motion.dart';
import 'living_surfaces.dart';
import 'prism_presence.dart';
import 'prism_social_activity.dart';
import 'prism_widgets.dart';
import 'v2_tokens.dart';

class PrismCinema extends StatefulWidget {
  const PrismCinema({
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
  State<PrismCinema> createState() => _PrismCinemaState();
}

class _PrismCinemaState extends State<PrismCinema> with WidgetsBindingObserver {
  bool _resumed = true;
  final _visited = <int>{0};
  late final _tab = ValueNotifier(widget.tab.clamp(0, 2));

  @override
  void didUpdateWidget(PrismCinema oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tab != widget.tab) _tab.value = widget.tab.clamp(0, 2);
  }

  final _dockFocus = FocusNode();
  final _theatreFocus = FocusNode();
  bool _dockHidden = false;
  FocusNode? _dockReturnFocus;
  TextEditingValue? _suspendedDraft;
  final _chatFocus = FocusScopeNode();
  FocusNode? _chatReturnFocus;

  void _syncDockFocus(bool hidden) {
    if (hidden == _dockHidden) return;
    _dockHidden = hidden;
    if (hidden) {
      if (!_dockFocus.hasFocus) return;
      _dockReturnFocus = FocusManager.instance.primaryFocus;
      if (_chatFocus.hasFocus) _suspendedDraft = widget.draft.controller.value;
    }
    final target = hidden ? _theatreFocus : _dockReturnFocus;
    final editing = _suspendedDraft;
    if (!hidden) {
      _dockReturnFocus = null;
      _suspendedDraft = null;
    }
    if (target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _dockHidden != hidden ||
          !_resumed ||
          target.context == null ||
          !target.canRequestFocus ||
          ModalRoute.isCurrentOf(context) == false) {
        return;
      }
      target.requestFocus();
      if (!hidden && editing != null) {
        Future.microtask(() {
          if (!mounted || _dockHidden || !target.hasPrimaryFocus) return;
          final controller = widget.draft.controller;
          if (controller.text == editing.text) controller.value = editing;
        });
      }
    });
  }

  void _select(int index) {
    if (_tab.value == 0 && index != 0) {
      _chatReturnFocus = _chatFocus.hasFocus
          ? FocusManager.instance.primaryFocus
          : null;
    }
    if (_tab.value == index) return;
    _tab.value = index;
    widget.select(index);
    final target = _chatReturnFocus;
    if (index == 0 && target != null) {
      _chatReturnFocus = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _resumed &&
            !_dockHidden &&
            _tab.value == 0 &&
            target.context != null &&
            target.canRequestFocus &&
            ModalRoute.isCurrentOf(context) != false) {
          target.requestFocus();
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resumed =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted) setState(() => _resumed = state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tab.dispose();
    _dockFocus.dispose();
    _theatreFocus.dispose();
    _chatFocus.dispose();
    super.dispose();
  }

  Widget _buildDock(Room room, bool hide) {
    final panels = [
      FocusScope(
        node: _chatFocus,
        child: ChatPanel(room: room, embedded: true, draft: widget.draft),
      ),
      PeoplePanel(room: room),
      VoicePanel(room: room, embedded: true),
    ];
    final tabs = <(int, bool), Widget>{};
    final queue = LivingEntry(
      index: 3,
      travel: 10,
      child: PrismAction(
        compact: true,
        icon: Icons.queue_play_next_rounded,
        label: 'Queue',
        onPressed: () => showRoomQueue(context),
      ),
    );
    final search = LivingControl(
      child: IconButton(
        tooltip: 'Search & play in this room',
        onPressed: () => showRoomSearch(context),
        icon: const Icon(Icons.search_rounded, size: 19),
      ),
    );
    return _DockVisibility(
      enabled: _resumed && !hide,
      child: PrismPane(
        cut: true,
        frosted: true,
        frostHeight: 56,
        padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
        child: ValueListenableBuilder<int>(
          valueListenable: _tab,
          builder: (context, tab, _) {
            _visited.add(tab);
            return Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ScrollConfiguration(
                        behavior: ScrollConfiguration.of(context).copyWith(
                          dragDevices: {
                            ...ScrollConfiguration.of(context).dragDevices,
                            PointerDeviceKind.mouse,
                          },
                        ),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              TextFieldTapRegion(
                                child: LivingIndicator(
                                  index: tab,
                                  rail: false,
                                  child: Row(
                                    children: [
                                      for (final (index, label) in [
                                        'Chat',
                                        'People',
                                        'Voice',
                                      ].indexed)
                                        tabs[(
                                          index,
                                          tab == index,
                                        )] ??= LivingEntry(
                                          index: index,
                                          travel: 10,
                                          child: Padding(
                                            padding: const EdgeInsets.only(
                                              right: 2,
                                              bottom: 0,
                                            ),
                                            child: PrismAction(
                                              compact: true,
                                              icon: const [
                                                Icons
                                                    .chat_bubble_outline_rounded,
                                                Icons.people_outline_rounded,
                                                Icons.mic_none_rounded,
                                              ][index],
                                              label: label,
                                              selected: tab == index,
                                              onPressed: () => _select(index),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              queue,
                            ],
                          ),
                        ),
                      ),
                    ),
                    search,
                  ],
                ),
                Expanded(
                  child: RepaintBoundary(
                    child: IndexedStack(
                      index: tab,
                      children: [
                        for (var index = 0; index < 3; index++)
                          ExcludeFocus(
                            excluding: index != tab,
                            child: LivingPage(
                              active: tab == index,
                              child: TickerMode(
                                enabled: index == tab,
                                child: !_visited.contains(index)
                                    ? const SizedBox.shrink()
                                    : index == 0
                                    ? panels[index]
                                    : AppUpdates(
                                        select: (state) => tab != index || hide
                                            ? false
                                            : _participants(
                                                state,
                                                room,
                                                index == 2,
                                              ),
                                        child: panels[index],
                                      ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = RoomUpdates.watch(context, RoomPart.layout);
    final room = widget.room;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    late final visibleDock = _buildDock(room, false);
    late final hiddenDock = _buildDock(room, true);
    final headers = <bool, Widget>{};
    final stage = RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: widget.player,
      ),
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final wide =
            bounds.maxWidth >= 900 ||
            bounds.maxWidth >= 700 && bounds.maxWidth > bounds.maxHeight;
        final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
        final compact =
            keyboard ||
            bounds.maxHeight <
                (largeText
                    ? 760
                    : wide
                    ? 540
                    : 640);
        final hide = wide && widget.theatre;
        _syncDockFocus(hide);
        final dock = hide ? hiddenDock : visibleDock;
        final frame = Padding(
          padding: EdgeInsets.fromLTRB(wide ? 24 : 10, 4, wide ? 24 : 10, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              headers[wide] ??= Row(
                children: [
                  const LivingControl(child: BackButton()),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Tooltip(
                          message: room.name,
                          child: Text(
                            room.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          "${room.isPublic ? 'PUBLIC' : 'PRIVATE'} ROOM / ${room.participants.length.toString().padLeft(2, '0')}",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            height: 1.2,
                            letterSpacing: .6,
                          ),
                        ),
                      ],
                    ),
                  ),
                  LivingControl(
                    child: IconButton(
                      tooltip: 'Invite',
                      onPressed: widget.invite,
                      icon: const Icon(Icons.person_add_alt_rounded),
                    ),
                  ),
                  if (wide)
                    LivingControl(
                      selected: hide,
                      child: IconButton(
                        focusNode: _theatreFocus,
                        tooltip: 'Theatre',
                        onPressed: widget.toggleTheatre,
                        icon: LivingChange(
                          value: hide,
                          direction: hide ? 1 : -1,
                          child: Icon(
                            hide
                                ? Icons.view_sidebar_outlined
                                : Icons.crop_landscape,
                          ),
                        ),
                      ),
                    ),
                  LivingControl(
                    key: const ValueKey('room-more'),
                    child: widget.more,
                  ),
                ],
              ),
              if (state.connection != ConnectionStatus.connected)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(switch (state.connection) {
                      ConnectionStatus.reconnecting => 'Reconnecting…',
                      ConnectionStatus.connecting => 'Connecting…',
                      _ => 'You’re offline',
                    }),
                  ),
                ),
              Expanded(
                key: const ValueKey('prism-room-stage-and-social'),
                child: Flex(
                  direction: wide ? Axis.horizontal : Axis.vertical,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Flexible(
                      flex: wide ? 1 : 0,
                      child: SizedBox(
                        height: wide
                            ? null
                            : math.min(
                                bounds.maxWidth * 9 / 16,
                                bounds.maxHeight *
                                    (compact
                                        ? .22
                                        : largeText
                                        ? .21
                                        : .28),
                              ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: stage),
                            if (wide && !compact)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 4,
                                ),
                                child: CinemaTitle(room.video.title),
                              ),
                            if (wide && !compact)
                              AppUpdates(
                                select: (_) => (
                                  room.participants.length,
                                  room.playing,
                                  _currentSpeaker(room),
                                ),
                                child: _PrismRoomStatus(room: room),
                              ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(
                      width: wide && !hide ? 20 : 0,
                      height: wide ? 0 : 10,
                    ),
                    Flexible(
                      flex: wide ? 0 : 1,
                      child: SizedBox(
                        width: wide
                            ? hide
                                  ? 0
                                  : (bounds.maxWidth * .37).clamp(340, 470)
                            : null,
                        child: Offstage(
                          offstage: hide,
                          child: Focus(
                            focusNode: _dockFocus,
                            canRequestFocus: false,
                            skipTraversal: true,
                            descendantsAreFocusable: !hide,
                            descendantsAreTraversable: !hide,
                            child: dock,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            if (!compact && !PrismEffects.of(context).solid)
              Positioned(
                top: -80,
                right: -80,
                width: math.min(420, bounds.maxWidth),
                height: math.min(420, bounds.maxWidth),
                child: const IgnorePointer(child: PrismSculpture()),
              ),
            frame,
          ],
        );
      },
    );
  }
}

List<Object?> _participants(AppState state, Room room, bool voice) => [
  state.self,
  state.canManage,
  state.isHost,
  room.allowVoice,
  room.sharing,
  if (voice)
    (
      state.media.speaker,
      state.media.voiceJoined,
      state.media.input,
      state.media.output,
      state.media.route,
      state.media.routes,
      state.media.error,
      state.media.connected,
      state.media.status,
      state.media.rtt,
    ),
  for (final person in room.participants)
    (
      person,
      person.role,
      person.isYou,
      person.voiceState,
      person.speaking,
      person.blocked,
      person.online,
      person.sync,
    ),
];

class CinemaTitle extends StatelessWidget {
  const CinemaTitle(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: title,
    triggerMode: TooltipTriggerMode.tap,
    excludeFromSemantics: true,
    child: Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
    ),
  );
}

class _DockVisibility extends StatelessWidget {
  const _DockVisibility({required this.enabled, required this.child});
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) => TickerMode(
    enabled: enabled && ModalRoute.isCurrentOf(context) != false,
    child: child,
  );
}

Participant? _currentSpeaker(Room room) => room.participants
    .where((person) => livingSpeaker(room, person))
    .firstOrNull;

class _PrismRoomStatus extends StatelessWidget {
  const _PrismRoomStatus({required this.room});
  final Room room;

  @override
  Widget build(BuildContext context) {
    AppScope.of(context);
    final speaker = _currentSpeaker(room);
    return PrismPane(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          LivingVoiceSignal.equalizer(context, speaker),
          const SizedBox(width: 12),
          Expanded(
            child: LivingEntry(
              key: ValueKey(speaker?.id),
              travel: 6,
              child: Text(
                speaker == null
                    ? '${room.participants.length} together · ${room.playing ? 'Playing' : 'Paused'}'
                    : '${speaker.name} is speaking',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
