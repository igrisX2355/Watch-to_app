import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/tokens.dart';
import '../theme/text_styles.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../state/room_updates.dart';
import '../widgets/ambient_background.dart';
import '../widgets/buttons.dart';
import '../widgets/avatar.dart';
import '../widgets/sync_badge.dart';
import '../widgets/feedback.dart';
import '../widgets/chat_panel.dart';
import '../widgets/people_panel.dart';
import '../widgets/voice_panel.dart';
import '../widgets/social_sheet.dart';
import '../widgets/share_stage.dart';
import '../widgets/room_settings_sheet.dart';
import '../widgets/player_settings_sheet.dart';
import '../widgets/room_search_sheet.dart';
import '../widgets/mesh_glow.dart';
import '../widgets/misc.dart';
import '../widgets/fluid_switcher.dart';
import '../widgets/room_video_surface.dart';
import '../widgets/cinema_player.dart';
import '../widgets/room_queue_sheet.dart';
import '../utils/utils.dart';
import '../soul_night/appearance.dart';
import '../soul_night/living_motion.dart';
import '../soul_night/cinema.dart';
import '../soul_night/souls.dart';
import '../soul_night/themes.dart';
import '../soul_night/prism_cinema.dart';
import '../soul_night/prism_widgets.dart';
import '../soul_night/prism_social_activity.dart';

enum _MobileTab { chat, people, voice }

class RoomScreen extends StatelessWidget {
  const RoomScreen({super.key, this.promptShare = false});
  final bool promptShare;
  @override
  Widget build(BuildContext context) => RoomUpdates(
    child: _RoomBody(promptShare: promptShare),
  );
}

class _RoomViewport extends StatelessWidget {
  const _RoomViewport({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: MediaQuery.removeViewInsets(
      context: context,
      removeBottom: true,
      child: SafeArea(child: child),
    ),
  );
}

class _RoomBody extends StatefulWidget {
  const _RoomBody({required this.promptShare});
  final bool promptShare;
  @override
  State<_RoomBody> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<_RoomBody> {
  _MobileTab _tab = _MobileTab.chat;
  bool _theatre = false;
  bool _fullscreen = false;
  bool _barrage = true;
  final _surface = GlobalKey();
  final _draft = ChatDraft();
  int _nightTab=0;
  final _mobileContent = GlobalKey();
  String? _trackedVideo;
  bool _enteredFullscreen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final room = RoomUpdates.watch(context, RoomPart.layout).activeRoom;
    if (_trackedVideo != room?.video.id) {
      _trackedVideo = room?.video.id;
      _enteredFullscreen = false;
    }
    if (room == null) {
      if (_fullscreen) unawaited(_systemBars(false));
      _fullscreen = false;
      return;
    }
    if(context.soulNight || context.appearance?.living == true){
      _enteredFullscreen=true;
      return;
    }
    if (_enteredFullscreen || !room.playing ||
        !(room.video.fromYouTube || room.video.isPlayable)) return;
    _enteredFullscreen = true;
    if (!_fullscreen) {
      _fullscreen = true;
      unawaited(_systemBars(true));
    }
  }

  Future<void> _systemBars(bool fullscreen) async {
    if (kIsWeb) return;
    if (defaultTargetPlatform == TargetPlatform.windows) {
      return const MethodChannel('watchto/player')
          .invokeMethod<void>('fullscreen', fullscreen);
    }
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await const MethodChannel('watchto/player')
          .invokeMethod<void>('fullscreen', fullscreen);
    } on MissingPluginException {
      await SystemChrome.setEnabledSystemUIMode(
        fullscreen ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      );
    }
  }

  void _toggleFullscreen() {
    _enteredFullscreen = true;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _fullscreen = !_fullscreen);
    unawaited(_systemBars(_fullscreen));
  }

  @override
  void dispose() {
    _draft.dispose();
    if (_fullscreen) unawaited(_systemBars(false));
    super.dispose();
  }

  bool _prompted = false;
  bool _requesting = false;

  Future<void> _requestShare(AppState state, Room room) async {
    if (_requesting ||
        !mounted ||
        room != state.activeRoom ||
        !state.isHost ||
        !state.remote ||
        state.connection != ConnectionStatus.connected ||
        state.media.room != room.id ||
        room.sharing != 'stopped' ||
        state.media.publishing ||
        room.video.id.isNotEmpty)
      return;
    setState(() => _requesting = true);
    try {
      await startScreen(context, state);
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  Widget _player(Room room) {
    if (room.video.id.isNotEmpty) return _videoPlayer(room);
    final state = AppScope.read(context);
    final ready =
        state.remote &&
        state.connection == ConnectionStatus.connected &&
        state.media.room == room.id &&
        !_requesting &&
        !state.media.publishing;
    if (widget.promptShare && !_prompted && state.isHost && ready) {
      _prompted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (ModalRoute.isCurrentOf(context) != true ||
            state.connection != ConnectionStatus.connected ||
            state.media.room != room.id) {
          _prompted = false;
          return;
        }
        unawaited(_requestShare(state, room));
      });
    }
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (state.isHost) ...[
              LivingControl(
                child: FilledButton.icon(
                  icon: const Icon(Icons.screen_share),
                  onPressed: ready ? () => _requestShare(state, room) : null,
                  label: const Text('Share screen'),
                ),
              ),
              LivingControl(
                child: TextButton(
                  onPressed: ready ? () => showRoomSearch(context) : null,
                  child: const Text('Choose YouTube video'),
                ),
              ),
            ] else
              const Text('Waiting for the host to share…'),
          ],
        ),
      ),
    );
  }

  Widget _videoPlayer(Room room) => CinemaPlayer(
    room: room,
    fullscreen: _fullscreen,
    barrage: _barrage,
    onFullscreen: _toggleFullscreen,
    onBarrage: () => setState(() => _barrage = !_barrage),
    surface: RoomVideoSurface(
      key: _surface,
      room: room,
      fit: _fullscreen && AppScope.read(context).forceFullscreen
          ? BoxFit.cover
          : BoxFit.contain,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final state = RoomUpdates.watch(context, RoomPart.layout);
    final room = state.activeRoom;
    final compact = context.isMedium;
    if (room == null) {
      return Scaffold(
        body: const Center(
          child: EmptyState(
            icon: Icons.movie_outlined,
            title: 'Room ended',
            message: 'This watch party has ended.',
          ),
        ),
      );
    }
    final sharing = state.remote && room.sharing != 'stopped';
    final livingRoom = !sharing && !_fullscreen && !state.solo &&
        context.appearance?.living == true;
    return PopScope(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _fullscreen) _toggleFullscreen();
        if (didPop) state.leaveRoom();
      },
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          if (_fullscreen)
            const SingleActivator(LogicalKeyboardKey.escape): _toggleFullscreen,
          const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
              showRoomSearch(context),
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
              showRoomSearch(context),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            resizeToAvoidBottomInset: !livingRoom,
            backgroundColor: Colors.transparent,
            bottomNavigationBar: state.remote && state.media.publishing && room.sharing=='stopped'
                ? SafeArea(child:ListTile(
                    leading:const Icon(Icons.screen_share_outlined),
                    title:Text(state.media.screenStarting?'Starting screen share…':'Sharing your screen'),
                    trailing:LivingChrome(child:LivingControl(child:TextButton(onPressed:state.media.stopVideo,child:const Text('Stop sharing')))),
                  )) : null,
            body: sharing ? ShareStage(key:ValueKey(room.id),room:room,fullscreen:_fullscreen,toggleFullscreen:_toggleFullscreen) : _fullscreen
                ? _player(room)
                : livingRoom
                ? PrismScene(
                    living: true,
                    stationary: true,
                    child: _RoomViewport(
                      child: PrismCinema(
                        room: room,
                        player: _player(room),
                        more: _moreMenu(context, room),
                        invite: () => _invite(context, room),
                        theatre: _theatre,
                        toggleTheatre: () => setState(() => _theatre = !_theatre),
                        draft: _draft,
                        tab: _nightTab,
                        select: (index) => _nightTab = index,
                      ),
                    ),
                  )
                : AmbientBackground(
                    player: true,
                    child: SafeArea(
                      top: true,
                      child: state.solo
                          ? _solo(context, state, room)
                          : context.soulNight
                          ? SocialCinema(room:room,player:_player(room),more:_moreMenu(context,room),invite:()=>_invite(context,room),theatre:_theatre,toggleTheatre:()=>setState(()=>_theatre=!_theatre),draft:_draft,tab:_nightTab,select:(index)=>setState(()=>_nightTab=index))
                          : compact
                          ? _mobile(context, state, room)
                          : _desktop(context, state, room),
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _solo(BuildContext context, AppState state, Room room) {
    final palette = context.palette;
    final type = context.type;
    final information = ListView(
      padding: const EdgeInsets.all(18),
      children: [
        LivingEntry(
          child: context.appearance?.living == true
              ? CinemaTitle(room.video.title)
              : Text(room.video.title, style: type.h2),
        ),
        const SizedBox(height: 6),
        Text(
          room.video.channel,
          style: type.body.copyWith(color: palette.textSecondary),
        ),
        const SizedBox(height: 22),
        LivingEntry(index: 1, child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: palette.panel,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: palette.borderStrong),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if(context.soulNight) const Momo(mood:Mood.wave) else Icon(Icons.groups_rounded, color: palette.accentStrong),
                  const SizedBox(width: 10),
                  Expanded(child: Text('Watch together', style: type.title)),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Start a private room from this moment.',
                style: type.body.copyWith(color: palette.textSecondary),
              ),
              const SizedBox(height: 16),
              LivingControl(child: WtButton(
                label: 'Create room',
                icon: Icons.group_add_rounded,
                expand: true,
                onPressed: state.startWatchParty,
              )),
            ],
          ),
        )),
      ],
    );
    final details = context.appearance?.living == true
        ? PrismScene(living: true, stationary: true, child: information)
        : information;
    return Column(
      children: [
        LivingChrome(child: Row(
          children: [
            const LivingControl(child: BackButton()),
            Expanded(child: Text('Now playing', style: type.title)),
            LivingControl(child: IconButton(
              tooltip: 'Player settings',
              icon: const Icon(Icons.tune_rounded),
              onPressed: () => showPlayerSettings(context),
            )),
          ],
        )),
        Expanded(
          child: LayoutBuilder(
            builder: (context, bounds) {
              if (bounds.maxWidth >= 680 ||
                  bounds.maxWidth > bounds.maxHeight &&
                      bounds.maxWidth >= 540) {
                return Row(
                  children: [
                    Expanded(child: _player(room)),
                    SizedBox(
                      width: (bounds.maxWidth * .37).clamp(240, 410),
                      child: details,
                    ),
                  ],
                );
              }
              return Column(
                children: [
                  SizedBox(
                    height: (bounds.maxWidth * 9 / 16).clamp(
                      0.0,
                      bounds.maxHeight * .6,
                    ),
                    child: _player(room),
                  ),
                  Expanded(child: details),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  // ----- DESKTOP ------------------------------------------------------------
  Widget _desktop(BuildContext context, AppState state, Room room) {
    return Column(
      children: [
        _topBar(context, state, room),
        if (state.connection != ConnectionStatus.connected)
          _banner(context, state),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Column(
                  children: [
                    Expanded(child: _videoStage(context, state, room)),
                    _presenceStrip(context, state, room),
                  ],
                ),
              ),
              if (!_theatre) ..._panels(context, state, room),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _panels(BuildContext context, AppState state, Room room) {
    final showChat = state.chatOpen;
    final showPeople = state.peopleOpen;
    if (!showChat && !showPeople) return const [];
    final both = showChat && showPeople;
    return [
      const SizedBox(width: Spacing.s3),
      if (showPeople)
        SizedBox(
          width: both
              ? (MediaQuery.sizeOf(context).width * .24).clamp(248, 288)
              : 360,
          child: _panelShell(context, PeoplePanel(room: room)),
        ),
      if (both) const SizedBox(width: Spacing.s3),
      if (showChat)
        SizedBox(
          width: both
              ? (MediaQuery.sizeOf(context).width * .27).clamp(272, 324)
              : 360,
          child: _panelShell(context, ChatPanel(room: room,draft:_draft)),
        ),
      const SizedBox(width: Spacing.s3),
    ];
  }

  Widget _panelShell(BuildContext context, Widget child) {
    final p = context.palette;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: Spacing.s3),
      decoration: p.socialPanel(BorderRadius.circular(Radii.desktopPanel)),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  Widget _topBar(BuildContext context, AppState state, Room room) {
    final p = context.palette;
    final t = context.type;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s4,
        Spacing.s3,
        Spacing.s4,
        Spacing.s2,
      ),
      child: Row(
        children: [
          WtIconButton(
            icon: Icons.arrow_back_rounded,
            tooltip: 'Leave room',
            onPressed: () {
              state.leaveRoom();
              Navigator.of(context).pop();
            },
          ),
          const SizedBox(width: Spacing.s3),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        room.name,
                        style: t.h3,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: Spacing.s2),
                    _roomLivePill(context, state, room),
                  ],
                ),
                Row(
                  children: [
                    StatusDotSmall(
                      color: room.playing ? p.signalSync : p.signalWarning,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        room.playing
                            ? 'Now playing · ${room.video.title}'
                            : 'Paused · ${room.video.title}',
                        style: t.caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: Spacing.s3),
          _searchPill(
            context,
            compact: MediaQuery.textScalerOf(context).scale(14) > 20,
          ),
          _queueButton(context, room),
          const SizedBox(width: Spacing.s2),
          WtButton(
            label: 'Invite',
            icon: Icons.link_rounded,
            variant: WtButtonVariant.secondary,
            size: WtButtonSize.sm,
            onPressed: () => _invite(context, room),
          ),
          const SizedBox(width: Spacing.s2),
          WtIconButton(
            icon: Icons.group_rounded,
            tooltip: 'People',
            active: state.peopleOpen,
            onPressed: state.togglePeople,
          ),
          const SizedBox(width: Spacing.s2),
          WtIconButton(
            icon: Icons.chat_bubble_rounded,
            tooltip: 'Chat',
            active: state.chatOpen,
            onPressed: state.toggleChat,
          ),
          const SizedBox(width: Spacing.s2),
          WtIconButton(
            icon: _theatre
                ? Icons.fullscreen_exit_rounded
                : Icons.fullscreen_rounded,
            tooltip: 'Theatre',
            onPressed: () => setState(() => _theatre = !_theatre),
          ),
          const SizedBox(width: Spacing.s2),
          _moreMenu(context, room),
        ],
      ),
    );
  }

  Widget _roomLivePill(BuildContext context, AppState state, Room room) {
    final p = context.palette;
    final t = context.type;
    final live = room.playing;
    final color = live ? p.signalSync : p.signalWarning;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(Radii.pill),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(
            live ? 'LIVE' : 'PAUSED',
            style: t.overline.copyWith(
              color: color,
              fontSize: 11,
              letterSpacing: 0.8,
            ),
          ),
        ],
      ),
    );
  }

  Widget _searchPill(BuildContext context, {required bool compact}) {
    final p = context.palette;
    final t = context.type;
    if (compact) {
      return WtIconButton(
        tooltip: 'Search & play',
        icon: Icons.search_rounded,
        onPressed: () => showRoomSearch(context),
      );
    }
    return InkWell(
      borderRadius: BorderRadius.circular(Radii.pill),
      onTap: () => showRoomSearch(context),
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: Spacing.s4),
        decoration: BoxDecoration(
          color: p.glassRegular,
          borderRadius: BorderRadius.circular(Radii.pill),
          border: Border.all(color: p.borderHairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_rounded, size: 18, color: p.textTertiary),
            const SizedBox(width: Spacing.s2),
            Text(
              'Search & play',
              style: t.label.copyWith(color: p.textSecondary),
            ),
            const SizedBox(width: Spacing.s3),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: p.glassThick,
                borderRadius: BorderRadius.circular(Radii.xs),
              ),
              child: Text(
                defaultTargetPlatform == TargetPlatform.macOS ? '⌘K' : 'Ctrl K',
                style: t.caption.copyWith(fontSize: 12, color: p.textTertiary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _moreMenu(BuildContext context, Room room) {
    final p = context.palette;
    final state = AppScope.read(context);
    return PopupMenuButton<String>(
      popUpAnimationStyle: context.appearance?.living == true
          ? context.sheetMotion
          : null,
      tooltip: 'More',
      offset: const Offset(0, 44),
      color: p.bgOverlay,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.md),
        side: BorderSide(color: p.borderHairline),
      ),
      icon: Icon(Icons.more_horiz_rounded, color: p.textSecondary),
      onSelected: (v) {
        switch (v) {
          case 'screen':
            startScreen(context,state);
            break;
          case 'appearance':
            showThemes(context);
            break;
          case 'room':
            showRoomSettings(context, room);
            break;
          case 'player':
            showPlayerSettings(context);
            break;
          case 'search':
            showRoomSearch(context);
            break;
          case 'queue':
            showRoomQueue(context);
            break;
        }
      },
      itemBuilder: (context) => [
        for (final (index, option) in [
          if (state.canShareScreen) ('screen', 'Share screen'),
          ('player', 'Player settings'),
          ('room', 'Room settings'),
          ('appearance', 'My appearance'),
          ('search', 'Search & play'),
          ('queue', 'Queue'),
        ].indexed)
          livingRoomMenuItem(
            context,
            value: option.$1,
            index: index,
            child: Text(option.$2),
          ),
      ],
    );
  }

  Widget _banner(BuildContext context, AppState state) {
    final p = context.palette;
    final t = context.type;
    final reconnecting = state.connection == ConnectionStatus.reconnecting;
    return Container(
      margin: const EdgeInsets.symmetric(
        horizontal: Spacing.s4,
        vertical: Spacing.s2,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s4,
        vertical: Spacing.s3,
      ),
      decoration: BoxDecoration(
        color: (reconnecting ? p.signalWarning : p.signalDanger).withValues(
          alpha: 0.14,
        ),
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(
          color: (reconnecting ? p.signalWarning : p.signalDanger).withValues(
            alpha: 0.4,
          ),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation(
                reconnecting ? p.signalWarning : p.signalDanger,
              ),
            ),
          ),
          const SizedBox(width: Spacing.s3),
          Expanded(
            child: Text(
              reconnecting
                  ? 'Reconnecting… · Video paused'
                  : 'You’re offline · Video paused',
              style: t.label,
            ),
          ),
        ],
      ),
    );
  }

  Widget _videoStage(BuildContext context, AppState state, Room room) {
    final p = context.palette;
    final disabled = state.connection != ConnectionStatus.connected;
    return MeshGlow(
      seed: room.video.posterSeed,
      intensity: .38,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
        child: Column(
          children: [
            Expanded(
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: p.bgPlayer,
                  borderRadius: BorderRadius.circular(Radii.lg),
                  boxShadow: WtElevation.e2(p.isDark),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RoomVideoSurface(key: _surface, room: room),
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: () => _tryPlay(context, state),
                      ),
                    ),
                    if ((!room.playing || disabled) &&
                        state.playbackError == null)
                      Center(
                        child: Material(
                          color: const Color(0xb2231834),
                          shape: const CircleBorder(
                            side: BorderSide(color: Colors.white38),
                          ),
                          child: IconButton(
                            iconSize: 38,
                            padding: const EdgeInsets.all(16),
                            onPressed: () => _tryPlay(context, state),
                            color: Colors.white,
                            icon: disabled
                                ? const CircularProgressIndicator(
                                    strokeWidth: 2,
                                  )
                                : Icon(
                                    state.isHost
                                        ? Icons.play_arrow_rounded
                                        : Icons.lock_outline_rounded,
                                  ),
                          ),
                        ),
                      ),
                    if (disabled)
                      const IgnorePointer(
                        child: ColoredBox(color: Colors.black38),
                      ),
                    Positioned(
                      left: 12,
                      right: 8,
                      top: 8,
                      child: Row(
                        children: [
                          SyncBadge(
                            state: disabled || state.buffering
                                ? SyncState.buffering
                                : SyncState.inSync,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: state.isHost
                                  ? null
                                  : _hostChip(context, room),
                            ),
                          ),
                          if (state.remote && parseRoomInvite(room.code) != null)
                            _codeChip(context, room),
                          IconButton(
                            tooltip: 'Fullscreen',
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.black54,
                              foregroundColor: Colors.white,
                            ),
                            onPressed: _toggleFullscreen,
                            icon: const Icon(Icons.fullscreen_rounded),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            ListenableBuilder(
              listenable: state.playbackProgress,
              builder: (context, _) => _controls(context, state, room),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hostChip(BuildContext context, Room room) {
    final p = context.palette;
    final t = context.type;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(Radii.pill),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.workspace_premium_rounded,
            size: 13,
            color: p.accentStrong,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              '${room.host?.name ?? 'Host'} controls',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.caption.copyWith(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  Widget _codeChip(BuildContext context, Room room) {
    final t = context.type;
    return InkWell(
      borderRadius: BorderRadius.circular(Radii.pill),
      onTap: () => _invite(context, room),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(Radii.pill),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.link_rounded, size: 13, color: Colors.white70),
            const SizedBox(width: 5),
            Text(
              room.code,
              style: t.mono.copyWith(color: Colors.white, letterSpacing: 1.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _controls(BuildContext context, AppState state, Room room) {
    final p = context.palette;
    final t = context.type;
    final host = state.isHost;
    final duration = room.video.durationSec;
    final dur = duration.toDouble();
    final pos = room.positionSec.clamp(0, duration).toDouble();
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s3,
        vertical: Spacing.s2,
      ),
      decoration: BoxDecoration(
        color: const Color(0xff121122),
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              activeTrackColor: WatchtoPalette.dark.accentBase,
              inactiveTrackColor: Colors.white.withValues(alpha: 0.22),
              thumbColor: Colors.white,
              overlayColor: p.accentSoft,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(
              value: pos,
              max: dur <= 0 ? 1 : dur,
              secondaryTrackValue: state.bufferedUntilSec
                  .clamp(0, duration)
                  .toDouble(),
              secondaryActiveColor: Colors.white54,
              onChanged: host && duration > 0
                  ? (v) => state.seekTo(v.round())
                  : null,
            ),
          ),
          Row(
            children: [
              _cBtn(
                context,
                host
                    ? (room.wantsPlay
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded)
                    : Icons.lock_outline_rounded,
                host
                    ? (room.wantsPlay ? 'Pause' : 'Play')
                    : 'Host controls playback',
                () => _tryPlay(context, state),
                big: true,
              ),
              const SizedBox(width: Spacing.s2),
              _cBtn(
                context,
                Icons.replay_10_rounded,
                'Back 10s',
                () => host ? state.skip(-10) : _lockedToast(context),
              ),
              _cBtn(
                context,
                Icons.forward_10_rounded,
                'Forward 10s',
                () => host ? state.skip(10) : _lockedToast(context),
              ),
              const SizedBox(width: Spacing.s3),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${formatDuration(room.positionSec)}  /  ${formatDuration(duration)}',
                    style: t.mono.copyWith(color: Colors.white),
                  ),
                ),
              ),
              _speedChip(context, state, room),
              const SizedBox(width: Spacing.s2),
              _cBtn(
                context,
                room.captionsOn
                    ? Icons.closed_caption_rounded
                    : Icons.subtitles_rounded,
                'Captions',
                state.toggleCaptions,
                active: room.captionsOn,
              ),
              _cBtn(
                context,
                Icons.settings_rounded,
                'Player settings',
                () => showPlayerSettings(context),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _cBtn(
    BuildContext context,
    IconData icon,
    String tip,
    VoidCallback onTap, {
    bool big = false,
    bool active = false,
  }) {
    return IconButton(
      tooltip: tip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(40),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor: big
            ? const Color(0xff733ce6)
            : active
            ? WatchtoPalette.dark.accentSoft
            : Colors.transparent,
        foregroundColor: active
            ? WatchtoPalette.dark.accentStrong
            : Colors.white,
      ),
      icon: Icon(icon, size: big ? 24 : 21),
    );
  }

  Widget _speedChip(BuildContext context, AppState state, Room room) {
    final p = context.palette;
    final t = context.type;
    return Tooltip(
      message: state.isHost ? 'Playback speed' : 'Speed (host)',
      child: GestureDetector(
        onTap: () => showPlayerSettings(context),
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: room.rate != 1.0 ? 0.2 : 0.1),
            borderRadius: BorderRadius.circular(Radii.pill),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.speed_rounded,
                size: 13,
                color: room.rate != 1.0 ? p.accentStrong : Colors.white70,
              ),
              const SizedBox(width: 4),
              Text(
                _speedLabel(room.rate),
                style: t.mono.copyWith(color: Colors.white, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _speedLabel(double r) {
    final s = r == r.roundToDouble() ? r.toStringAsFixed(1) : r.toString();
    return '$s×';
  }

  Widget _presenceStrip(BuildContext context, AppState state, Room room) {
    final p = context.palette;
    final t = context.type;
    final talking = room.participants.where((e) => e.speaking).length;
    final me = state.self;
    final muted =
        me?.voiceState == VoiceState.muted ||
        me?.voiceState == VoiceState.deafened;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s5,
        Spacing.s2,
        Spacing.s4,
        Spacing.s3,
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final member in room.participants.take(6))
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: WtAvatar(
                        seed: member.avatarSeed,
                        name: member.name,
                        size: 30,
                        voiceState: member.voiceState,
                        speaking: member.speaking,
                      ),
                    ),
                  if (talking > 0) ...[
                    Icon(
                      Icons.graphic_eq_rounded,
                      size: 16,
                      color: p.signalSync,
                    ),
                    Text(
                      '$talking talking',
                      style: t.caption.copyWith(color: p.signalSync),
                    ),
                  ],
                ],
              ),
            ),
          ),
          _stripBtn(
            context,
            muted ? Icons.mic_off_rounded : Icons.mic_rounded,
            'Mic',
            muted ? p.signalDanger : p.textSecondary,
            state.toggleSelfMute,
          ),
          _stripBtn(
            context,
            Icons.headset_rounded,
            'Deafen',
            me?.voiceState == VoiceState.deafened
                ? p.signalWarning
                : p.textSecondary,
            state.toggleSelfDeafen,
          ),
          _stripBtn(
            context,
            Icons.group_rounded,
            'People',
            p.textSecondary,
            state.togglePeople,
            active: state.peopleOpen,
          ),
        ],
      ),
    );
  }

  Widget _stripBtn(
    BuildContext context,
    IconData icon,
    String tip,
    Color color,
    VoidCallback onTap, {
    bool active = false,
  }) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: IconButton(
        tooltip: tip,
        onPressed: onTap,
        style: IconButton.styleFrom(
          minimumSize: const Size.square(WtSize.target),
          backgroundColor: active ? p.accentSoft : p.glassRegular,
          foregroundColor: active ? p.accentStrong : color,
        ),
        icon: Icon(icon, size: 21),
      ),
    );
  }

  Widget _mobile(BuildContext context, AppState state, Room room) {
    final p = context.palette;
    final t = context.type;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final self = state.self;
    final muted =
        self?.voiceState == VoiceState.muted ||
        self?.voiceState == VoiceState.deafened;
    Widget header() => Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
      child: Row(
        children: [
          WtIconButton(
            icon: Icons.arrow_back_rounded,
            tooltip: 'Leave',
            filled: false,
            size: WtSize.target,
            onPressed: () {
              state.leaveRoom();
              Navigator.of(context).pop();
            },
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  room.name,
                  style: t.h3,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Row(
                  children: [
                    StatusDotSmall(
                      color: room.playing ? p.signalSync : p.signalWarning,
                      size: 6,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        room.playing ? 'Live' : 'Paused',
                        style: t.caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          WtIconButton(
            icon: Icons.link_rounded,
            tooltip: 'Invite',
            filled: false,
            size: WtSize.target,
            onPressed: () => _invite(context, room),
          ),
          _queueButton(context, room),
          WtIconButton(
            icon: Icons.tune_rounded,
            tooltip: 'Player settings',
            filled: false,
            size: WtSize.target,
            onPressed: () => showPlayerSettings(context),
          ),
          _moreMenu(context, room),
        ],
      ),
    );
    final narrow = MediaQuery.sizeOf(context).width < 360;
    Widget presence() => MeshGlow(
      seed: room.video.posterSeed,
      intensity: .26,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            AvatarStack(
              participants: room.participants,
              size: narrow ? 28 : 32,
              max: narrow ? 2 : 3,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${room.participants.length} watching',
                style: narrow ? t.author : t.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            WtIconButton(
              icon: Icons.search_rounded,
              tooltip: 'Search & play in this room',
              filled: false,
              size: WtSize.target,
              onPressed: () => showRoomSearch(context),
            ),
            _stripBtn(
              context,
              muted ? Icons.mic_off_rounded : Icons.mic_rounded,
              muted ? 'Unmute' : 'Mute',
              muted ? p.signalDanger : p.signalSync,
              state.toggleSelfMute,
            ),
          ],
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final landscape =
            MediaQuery.orientationOf(context) == Orientation.landscape &&
            bounds.maxWidth >= 520;
        final panel = Container(
          clipBehavior: Clip.antiAlias,
          decoration: p.socialPanel(
            landscape
                ? BorderRadius.circular(Radii.desktopPanel)
                : const BorderRadius.vertical(top: Radius.circular(Radii.xl)),
          ),
          child: Column(
            children: [
              if (!keyboardOpen && landscape)
                Row(
                  children: [
                    const BackButton(),
                    Expanded(
                      child: Text(
                        room.name,
                        style: t.h3,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    _queueButton(context, room),
                    _moreMenu(context, room),
                  ],
                ),
              if (!keyboardOpen) _mobileTabs(context, p, t),
              Expanded(
                child: KeyedSubtree(
                  key: _mobileContent,
                  child: FluidSwitcher(
                    duration: WtMotion.panel,
                    child: KeyedSubtree(
                      key: ValueKey(_tab),
                      child: _mobilePanel(room),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
        if (landscape) {
          return Row(
            children: [
              Expanded(child: _player(room)),
              SizedBox(
                width: (bounds.maxWidth * .38).clamp(254, 364),
                child: panel,
              ),
            ],
          );
        }
        final reconnecting = state.connection != ConnectionStatus.connected;
        final short = bounds.maxHeight < 600 && reconnecting;
        final videoHeight = (bounds.maxWidth * 9 / 16).clamp(
          0.0,
          bounds.maxHeight *
              (keyboardOpen
                  ? .43
                  : short
                  ? .26
                  : .36),
        );
        return Column(
          children: [
            if (!keyboardOpen) header(),
            if (reconnecting) _banner(context, state),
            SizedBox(
              height: videoHeight,
              width: double.infinity,
              child: _player(room),
            ),
            if (!keyboardOpen) presence(),
            Expanded(child: panel),
          ],
        );
      },
    );
  }

  Widget _mobileTabs(
    BuildContext context,
    WatchtoPalette palette,
    WtType type,
  ) {
    Widget tab(_MobileTab tab, String label, IconData icon) {
      final active = _tab == tab;
      final color = active ? palette.accentStrong : palette.textSecondary;
      final large = MediaQuery.textScalerOf(context).scale(14) > 18;
      return Expanded(
        child: Semantics(
          selected: active,
          button: true,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => setState(() => _tab = tab),
              borderRadius: BorderRadius.circular(Radii.lg),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (!large) ...[
                      Icon(icon, size: 18, color: color),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: type.label.copyWith(
                          color: color,
                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedAlign(
            duration: context.motion(),
            curve: WtMotion.standard,
            alignment: AlignmentDirectional(_tab.index - 1.0, 0),
            child: FractionallySizedBox(
              widthFactor: 1 / 3,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    height: 36,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: palette.accentSoft,
                      borderRadius: BorderRadius.circular(Radii.lg),
                    ),
                  ),
                  Container(
                    height: 3,
                    width: 28,
                    decoration: BoxDecoration(
                      color: palette.accentBase,
                      borderRadius: BorderRadius.circular(2),
                      boxShadow: [
                        BoxShadow(color: palette.accentSoft, blurRadius: 7),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Row(
            children: [
              tab(
                _MobileTab.chat,
                _tab != _MobileTab.chat &&
                        (AppScope.of(context).activeRoom?.unread ?? 0) > 0
                    ? 'Chat •'
                    : 'Chat',
                Icons.chat_bubble_rounded,
              ),
              tab(_MobileTab.people, 'People', Icons.group_rounded),
              tab(_MobileTab.voice, 'Voice', Icons.headset_rounded),
            ],
          ),
        ],
      ),
    );
  }

  Widget _mobilePanel(Room room) {
    switch (_tab) {
      case _MobileTab.chat:
        return ChatPanel(room: room, embedded: true,draft:_draft);
      case _MobileTab.people:
        return PeoplePanel(room: room, embedded: true);
      case _MobileTab.voice:
        return VoicePanel(room: room, embedded: true);
    }
  }

  // ----- shared -------------------------------------------------------------
  void _tryPlay(BuildContext context, AppState state) {
    if (state.youtubeHandoffId != null) {
      unawaited(openYouTubeVideo(context, state));
    } else if (state.isHost) {
      state.togglePlayback();
    } else {
      _lockedToast(context);
    }
  }

  Widget _queueButton(BuildContext context, Room room) => IconButton(
    style: IconButton.styleFrom(minimumSize: const Size.square(WtSize.target)),
    tooltip: 'Queue (${room.queue.length})',
    icon: Badge(
      isLabelVisible: room.queue.isNotEmpty,
      label: Text('${room.queue.length}'),
      child: const Icon(Icons.queue_music_rounded),
    ),
    onPressed: () => showRoomQueue(context),
  );

  void _lockedToast(BuildContext context) => showWtToast(
    context,
    'Only the host can control playback',
    icon: Icons.lock_outline_rounded,
    color: context.palette.signalWarning,
  );

  void _invite(BuildContext context, Room room) {
    final state = AppScope.read(context);
    final code = state.remote ? parseRoomInvite(room.code) : null;
    if (code != null) {
      final prism = context.appearance?.living == true;
      showModalBottomSheet<void>(
        context: context,
        useSafeArea: prism,
        isScrollControlled: prism,
        sheetAnimationStyle: context.sheetMotion,
        backgroundColor: prism ? Colors.transparent : null,
        showDragHandle: !prism,
        builder: (sheet) {
          final entries = <Widget>[
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Copy room code'),
              subtitle: Text(code),
              onTap: () {
                Navigator.pop(sheet);
                unawaited(copyRoomInvite(context, code));
              },
            ),
            ListTile(
              leading: const Icon(Icons.link),
              title: const Text('Copy room link'),
              onTap: () {
                Navigator.pop(sheet);
                unawaited(copyRoomInvite(context, code, link: true));
              },
            ),
            ListTile(
              leading: const Icon(Icons.people_alt_outlined),
              title: const Text('Friends & invites'),
              onTap: () {
                Navigator.pop(sheet);
                showFriends(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.headset_mic),
              title: const Text('Group voice'),
              onTap: () {
                Navigator.pop(sheet);
                showRoomPanel(context, VoicePanel(room: room));
              },
            ),
            if (state.canShareScreen)
              ListTile(
                leading: const Icon(Icons.screen_share_outlined),
                title: const Text('Share screen'),
                onTap: () {
                  Navigator.pop(sheet);
                  startScreen(context, state);
                },
              ),
          ];
          final content = SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: prism
                    ? [
                        for (final (index, entry) in entries.indexed)
                          LivingEntry(
                            index: index,
                            child: LivingControl(card: true, child: entry),
                          ),
                      ]
                    : entries,
              ),
            ),
          );
          return prism
              ? PrismRoomSheet(title: 'Invite', child: content)
              : content;
        },
      );
      return;
    }
    if (!state.backendReady && !state.solo) {
      unawaited(copyRoomInvite(context, room.code));
    } else {
      showWtToast(context, 'Invites are only available in online rooms.');
    }
  }
}

class StatusDotSmall extends StatelessWidget {
  const StatusDotSmall({super.key, required this.color, this.size = 8});
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}
