import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../state/app_state.dart';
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
    required this.barrage,
    required this.toggleBarrage,
    required this.draft,
    required this.tab,
    required this.select,
  });

  final Room room;
  final Widget player, more;
  final VoidCallback invite, toggleTheatre, toggleBarrage;
  final bool theatre, barrage;
  final ChatDraft draft;
  final int tab;
  final ValueChanged<int> select;

  @override
  State<PrismCinema> createState() => _PrismCinemaState();
}

class _PrismCinemaState extends State<PrismCinema> with WidgetsBindingObserver {
  bool _resumed = true;
  final _visited = <int>{0};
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
    if (widget.tab == 0 && index != 0) {
      _chatReturnFocus = _chatFocus.hasFocus
          ? FocusManager.instance.primaryFocus
          : null;
    }
    widget.select(index);
    final target = _chatReturnFocus;
    if (index == 0 && target != null) {
      _chatReturnFocus = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _resumed &&
            !_dockHidden &&
            widget.tab == 0 &&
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
    _dockFocus.dispose();
    _theatreFocus.dispose();
    _chatFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final room = widget.room;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final tab = widget.tab.clamp(0, 2);
    _visited.add(tab);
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
        final dock = TickerMode(
          enabled:
              _resumed && !hide && ModalRoute.isCurrentOf(context) != false,
          child: PrismPane(
            cut: true,
            frosted: true,
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Column(
              children: [
                if (!compact)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: LivingEntry(
                            key: ValueKey(tab),
                            travel: 8,
                            child: Text(
                              switch (tab) {
                                1 => 'THE COMPANY',
                                2 => 'VOICE LOUNGE',
                                _ => 'THE CONVERSATION',
                              },
                              style: const TextStyle(
                                fontSize: 12,
                                letterSpacing: 1.6,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        LivingControl(
                          child: IconButton(
                            tooltip: 'Search & play in this room',
                            onPressed: () => showRoomSearch(context),
                            icon: const Icon(Icons.search_rounded),
                          ),
                        ),
                      ],
                    ),
                  ),
                ScrollConfiguration(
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
                        LivingIndicator(
                          index: tab,
                          rail: false,
                          child: Row(
                            children: [
                              for (final (index, label) in [
                                'Chat',
                                'People',
                                'Voice',
                              ].indexed)
                                LivingEntry(
                                  index: index,
                                  travel: 10,
                                  child: Padding(
                                    padding: const EdgeInsets.only(
                                      right: 6,
                                      bottom: 8,
                                    ),
                                    child: TextFieldTapRegion(
                                      child: PrismAction(
                                        label: label,
                                        selected: tab == index,
                                        onPressed: () => _select(index),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        LivingEntry(
                          index: 3,
                          travel: 10,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: PrismAction(
                              label: 'Queue',
                              onPressed: () => showRoomQueue(context),
                            ),
                          ),
                        ),
                        if (compact)
                          Padding(
                            padding: const EdgeInsets.only(left: 6, bottom: 8),
                            child: PrismAction(
                              label: widget.barrage
                                  ? 'Barrage on'
                                  : 'Barrage off',
                              selected: widget.barrage,
                              onPressed: widget.toggleBarrage,
                            ),
                          ),
                        if (compact)
                          LivingControl(
                            child: IconButton(
                              tooltip: 'Search & play in this room',
                              onPressed: () => showRoomSearch(context),
                              icon: const Icon(Icons.search_rounded),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: IndexedStack(
                    index: tab,
                    children: [
                      for (var index = 0; index < 3; index++)
                        TickerMode(
                          enabled: index == tab,
                          child: !_visited.contains(index)
                              ? const SizedBox.shrink()
                              : ExcludeFocus(
                                  excluding: index != tab,
                                  child: LivingPage(
                                    active: index == tab,
                                    child: switch (index) {
                                      1 => PeoplePanel(room: room),
                                      2 => VoicePanel(
                                        room: room,
                                        embedded: true,
                                      ),
                                      _ => FocusScope(
                                        node: _chatFocus,
                                        child: ChatPanel(
                                          room: room,
                                          embedded: true,
                                          draft: widget.draft,
                                        ),
                                      ),
                                    },
                                  ),
                                ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
        final stage = RepaintBoundary(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: widget.player,
          ),
        );
        final frame = Padding(
          padding: EdgeInsets.fromLTRB(wide ? 24 : 10, 4, wide ? 24 : 10, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const LivingControl(child: BackButton()),
                  Expanded(
                    child: Text(
                      '${room.isPublic ? 'PUBLIC' : 'PRIVATE'} ROOM / '
                      '${room.participants.length.toString().padLeft(2, '0')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, letterSpacing: 1.5),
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
              if (!compact)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
                  child: Text(
                    room.name.toUpperCase(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: wide ? 48 : 30,
                      height: 1.02,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1.5,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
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
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  16,
                                  12,
                                  8,
                                ),
                                child: Text(
                                  room.video.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            if (wide && !compact) _PrismRoomStatus(room: room),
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
              if (!compact)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: LivingChange(
                          value: (
                            state.connection,
                            state.buffering,
                            room.playing,
                            widget.barrage,
                          ),
                          child: Icon(
                            state.connection != ConnectionStatus.connected
                                ? Icons.cloud_off_outlined
                                : state.buffering
                                ? Icons.hourglass_top_rounded
                                : !room.playing
                                ? Icons.nightlight_outlined
                                : widget.barrage
                                ? Icons.auto_awesome
                                : Icons.diamond_outlined,
                            size: 18,
                          ),
                        ),
                      ),
                      const Expanded(
                        child: Text(
                          'SHARED VIEW',
                          style: TextStyle(fontSize: 11, letterSpacing: 2),
                        ),
                      ),
                      PrismAction(
                        label: widget.barrage ? 'Barrage on' : 'Barrage off',
                        selected: widget.barrage,
                        onPressed: widget.toggleBarrage,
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

class _PrismRoomStatus extends StatelessWidget {
  const _PrismRoomStatus({required this.room});
  final Room room;

  @override
  Widget build(BuildContext context) {
    final speaker = room.participants
        .where((person) => livingSpeaker(room, person))
        .firstOrNull;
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
