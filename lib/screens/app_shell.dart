import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/tokens.dart';
import '../theme/text_styles.dart';
import '../widgets/ambient_background.dart';
import '../widgets/glass_surface.dart';
import '../widgets/wordmark.dart';
import '../widgets/avatar.dart';
import '../state/app_state.dart';
import 'home_screen.dart';
import 'discovery_screen.dart';
import 'profile_screen.dart';
import 'create_room_screen.dart';
import 'join_room_screen.dart';
import '../routing/routes.dart';
import '../soul_night/appearance.dart';
import '../soul_night/lobby.dart';
import '../soul_night/prism_lobby.dart';
import '../soul_night/nightscape_lobby.dart';
import '../soul_night/prism_settings.dart';
import '../soul_night/prism_widgets.dart';
import '../soul_night/v2_tokens.dart';
import '../soul_night/living_motion.dart';
import '../soul_night/living_surfaces.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;
  UiExperience? _previousExperience;
  final _visited = {0};
  final _navigationFocus = List.generate(4, (_) => FocusNode());
  AppState? _state;
  (String?, String?, bool)? _identity;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
    if (identical(state, _state)) return;
    _state?.removeListener(_refreshIdentity);
    _state = state..addListener(_refreshIdentity);
    _identity = (
      state.user?.name,
      state.user?.avatarSeed,
      state.resolver == null,
    );
  }

  void _refreshIdentity() {
    final state = _state!;
    final identity = (
      state.user?.name,
      state.user?.avatarSeed,
      state.resolver == null,
    );
    if (identity == _identity || !mounted) return;
    setState(() => _identity = identity);
  }

  @override
  void dispose() {
    for (final node in _navigationFocus) {
      node.dispose();
    }
    _state?.removeListener(_refreshIdentity);
    super.dispose();
  }

  void _select(int index) {
    if (_navigationFocus[index].context != null) {
      _navigationFocus[index].requestFocus();
    } else {
      FocusScope.of(context).unfocus();
    }
    setState(() {
      _visited.add(index);
      _index = index;
    });
  }

  static const _destinations = <(IconData, String)>[
    (Icons.explore_rounded, 'Discover'),
    (Icons.groups_rounded, 'Rooms'),
    (Icons.person_rounded, 'Profile'),
  ];

  void _openCreate(BuildContext context) {
    Navigator.of(context).push(fadeRoute(const CreateRoomScreen()));
  }

  void _openJoin(BuildContext context) {
    Navigator.of(context).push(fadeRoute(const JoinRoomScreen()));
  }

  void _openProfile(BuildContext context) {
    Navigator.of(context).push(
      fadeRoute(
        const Scaffold(
          backgroundColor: PrismTokens.solidGlass,
          body: PrismScene(
            living: true,
            child: SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: LivingControl(
                        child: BackButton(
                          style: ButtonStyle(
                            minimumSize: WidgetStatePropertyAll(
                              Size.square(PrismTokens.target),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(child: ProfileScreen()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openDiscovery(BuildContext context) {
    Navigator.of(context).push(
      fadeRoute(
        const Scaffold(
          body: PrismScene(
            living: true,
            child: SafeArea(
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: LivingControl(
                      child: BackButton(
                        style: ButtonStyle(
                          minimumSize: WidgetStatePropertyAll(
                            Size.square(PrismTokens.target),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(child: DiscoveryScreen()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = context.isMedium;
    final state = _state!;
    final night = context.soulNight;
    final prism = context.appearance?.living == true;
    final sky = context.nightscape;
    final pages = sky
        ? [
            DiscoveryScreen(
              homeHeader: NightscapeLobby(
                onCreate: () => _openCreate(context),
                onJoin: () => _openJoin(context),
                onRooms: () => _select(2),
                onDiscover: () => _select(1),
                onProfile: () => _openProfile(context),
              ),
            ),
            const DiscoveryScreen(),
            PrismRooms(
              onCreate: () => _openCreate(context),
              onJoin: () => _openJoin(context),
              onDiscover: () => _select(1),
            ),
            PrismSettings(onProfile: () => _openProfile(context)),
          ]
        : prism
        ? [
            PrismLobby(
              onCreate: () => _openCreate(context),
              onJoin: () => _openJoin(context),
              onExplore: () => _select(1),
              onProfile: () => _openProfile(context),
            ),
            PrismRooms(
              onCreate: () => _openCreate(context),
              onJoin: () => _openJoin(context),
              onDiscover: () => _openDiscovery(context),
            ),
            PrismSettings(onProfile: () => _openProfile(context)),
          ]
        : night
        ? [
            CinemaLobby(
              onCreate: () => _openCreate(context),
              onJoin: () => _openJoin(context),
              onExplore: () => _select(1),
            ),
            const DiscoveryScreen(),
            const ProfileScreen(),
          ]
        : [
            const DiscoveryScreen(),
            HomeScreen(
              onCreate: () => _openCreate(context),
              onJoin: () => _openJoin(context),
            ),
            const ProfileScreen(),
          ];

    final experience = context.appearance?.experience ?? UiExperience.classic;
    final previous = _previousExperience;
    if (previous != null &&
        previous != experience &&
        (sky || previous == UiExperience.nightscape)) {
      final destinations = switch (sky ? previous : experience) {
        UiExperience.soulNight => sky ? const [0, 1, 3] : const [0, 1, 0, 2],
        UiExperience.classic => sky ? const [1, 2, 3] : const [0, 0, 1, 2],
        UiExperience.prismGlass => sky ? const [0, 2, 3] : const [0, 0, 1, 2],
        UiExperience.nightscape => const [0, 1, 2, 3],
      };
      final retained = _visited.map((tab) => destinations[tab]).toSet();
      _index = destinations[_index];
      _visited
        ..clear()
        ..addAll(retained);
    }
    _previousExperience = experience;
    final size = MediaQuery.sizeOf(context);

    final rail = !prism && (!compact || size.width >= 640 && size.height < 500);
    final topIsland = prism && size.width >= 768;
    final navigation = prism
        ? CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                  _select((_index - 1) % pages.length),
              const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                  _select((_index + 1) % pages.length),
              const SingleActivator(LogicalKeyboardKey.home): () => _select(0),
              const SingleActivator(LogicalKeyboardKey.end): () =>
                  _select(pages.length - 1),
            },
            child: PrismDock(
              index: _index,
              rail: rail,
              onSelect: _select,
              focusNodes: _navigationFocus,
            ),
          )
        : night
        ? NightDock(index: _index, rail: rail, onSelect: _select)
        : GlassSurface(
            tier: GlassTier.smoked,
            radius: BorderRadius.circular(Radii.xl),
            shadow: WtElevation.e2(context.palette.isDark),
            padding: const EdgeInsets.all(6),
            child: _Navigation(
              index: _index,
              rail: rail,
              destinations: _destinations,
              avatar: compact
                  ? null
                  : WtAvatar(
                      seed: state.user?.avatarSeed ?? 'you',
                      name: state.user?.name ?? 'You',
                      size: 36,
                      showRing: false,
                    ),
              onCreate: () => _openCreate(context),
              onJoin: compact ? () => _openJoin(context) : null,
              onSelect: _select,
            ),
          );
    final island = Padding(
      key: const ValueKey('prism-island'),
      padding: topIsland
          ? const EdgeInsets.fromLTRB(24, 16, 24, 8)
          : const EdgeInsets.fromLTRB(10, 4, 10, 10),
      child: Align(
        alignment: topIsland ? Alignment.centerLeft : Alignment.center,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: navigation,
        ),
      ),
    );
    final content = SafeArea(
      child: Flex(
        direction: rail ? Axis.horizontal : Axis.vertical,
        children: [
          if (topIsland) island,
          if (rail)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 12, 0, 12),
              child: SizedBox(width: prism ? 132 : 94, child: navigation),
            ),
          Expanded(
            key: const ValueKey('pages'),
            child: IndexedStack(
              index: _index,
              children: [
                for (final (index, page) in pages.indexed)
                  TickerMode(
                    enabled: index == _index,
                    child:
                        _visited.contains(index) ||
                            !night && !prism && state.resolver == null
                        ? prism
                              ? ExcludeFocus(
                                  excluding: index != _index,
                                  child: LivingPage(
                                    active: index == _index,
                                    child: page,
                                  ),
                                )
                              : page
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
          if (prism && !topIsland) island,
          if (!rail && !prism)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: navigation,
              ),
            ),
        ],
      ),
    );
    return Scaffold(
      body: prism
          ? PrismScene(
              living: true,
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(
                    LogicalKeyboardKey.tab,
                    control: true,
                  ): () =>
                      _select((_index + 1) % pages.length),
                  const SingleActivator(
                    LogicalKeyboardKey.tab,
                    control: true,
                    shift: true,
                  ): () =>
                      _select((_index - 1) % pages.length),
                },
                child: Focus(
                  autofocus: true,
                  skipTraversal: true,
                  child: content,
                ),
              ),
            )
          : AmbientBackground(child: content),
    );
  }
}

class _Navigation extends StatelessWidget {
  const _Navigation({
    required this.index,
    required this.destinations,
    required this.rail,
    required this.avatar,
    required this.onJoin,
    required this.onCreate,
    required this.onSelect,
  });
  final int index;
  final List<(IconData, String)> destinations;
  final bool rail;
  final Widget? avatar;
  final VoidCallback? onJoin;
  final VoidCallback onCreate;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget item(
      IconData icon,
      String label,
      VoidCallback press, {
      bool selected = false,
    }) {
      final color = selected ? palette.accentStrong : palette.textTertiary;
      return Semantics(
        selected: selected,
        button: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(Radii.md),
            onTap: press,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: rail ? 10 : 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: context.motion(),
                    curve: WtMotion.standard,
                    decoration: BoxDecoration(
                      color: selected ? palette.accentSoft : Colors.transparent,
                      borderRadius: BorderRadius.circular(Radii.lg),
                    ),
                    width: selected ? 44 : 32,
                    height: 28,
                    child: Icon(icon, size: WtSize.glyph, color: color),
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: context.type.caption.copyWith(
                        color: color,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget tab(int position) => item(
      destinations[position].$1,
      destinations[position].$2,
      () => onSelect(position),
      selected: index == position,
    );
    final create = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: palette.action,
            border: Border.all(color: Colors.white30),
            boxShadow: [BoxShadow(color: palette.accentSoft, blurRadius: 14)],
          ),
          child: IconButton(
            tooltip: 'Create',
            onPressed: onCreate,
            color: Colors.white,
            iconSize: 26,
            icon: const Icon(Icons.add_rounded),
          ),
        ),
        if (rail) Text('Create', style: context.type.caption),
      ],
    );
    final items = [
      tab(0),
      tab(1),
      create,
      tab(2),
      if (onJoin != null) item(Icons.login_rounded, 'Join', onJoin!),
    ];
    if (!rail) {
      return Row(children: [for (final child in items) Expanded(child: child)]);
    }
    return LayoutBuilder(
      builder: (context, bounds) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: bounds.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (avatar != null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: WatchMark(size: 36),
                ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: items,
              ),
              if (avatar != null)
                IconButton(
                  tooltip: 'Profile',
                  onPressed: () => onSelect(2),
                  icon: avatar!,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
