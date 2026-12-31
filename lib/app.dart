import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme/app_theme.dart';
import 'theme/tokens.dart';
import 'widgets/ambient_background.dart';
import 'widgets/wordmark.dart';
import 'state/app_state.dart';
import 'services/yt_service.dart';
import 'screens/welcome_screen.dart';
import 'screens/app_shell.dart';
import 'soul_night/appearance.dart';

class WatchtoApp extends StatefulWidget {
  const WatchtoApp({super.key, this.youtube});
  final YtService? youtube;
  @override
  State<WatchtoApp> createState() => _WatchtoAppState();
}

class _WatchtoAppState extends State<WatchtoApp> {
  late final AppState _state = AppState(youtube: widget.youtube);
  bool _loaded = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onStateChange: _state.lifecycle);
    _restore();
    _state.appearance.addListener(_updateTheme);
  }

  ThemeMode _theme = ThemeMode.dark;
  late UiExperience _experience = _state.appearance.experience;

  void _updateTheme() {
    if (_theme != _state.themeMode ||
        _experience != _state.appearance.experience) {
      setState(() {
        _theme = _state.themeMode;
        _experience = _state.appearance.experience;
      });
    }
  }

  Future<void> _restore() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (mounted) _state.restoreProfile(preferences);
    } catch (_) {
      if (!mounted) return;
    }
    if (mounted) setState(() => _loaded = true);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: _state,
      child: MaterialApp(
        title: 'Soul Watch',
        themeAnimationDuration: Duration.zero,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: _experience == UiExperience.soulNight
            ? AppTheme.soulNight()
            : AppTheme.dark(),
        themeMode: _experience == UiExperience.soulNight || _experience == UiExperience.nightscape
            ? ThemeMode.dark
            : _experience == UiExperience.prismGlass
            ? ThemeMode.light
            : _theme,
        builder: (context, child) =>
            AppearanceScope(appearance: _state.appearance, child: child!),
        home: _loaded
            ? const _ShellVisibility()
            : const Scaffold(
                body: AmbientBackground(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wordmark(size: 28),
                        SizedBox(height: 24),
                        CircularProgressIndicator(strokeWidth: 2),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _ShellVisibility extends StatelessWidget {
  const _ShellVisibility();

  @override
  Widget build(BuildContext context) => AppUpdates(
    select: TickerMode.valuesOf(context).enabled ? _visible : _covered,
    child: const _RootView(),
  );

  static Object? _visible(AppState state) => null;
  static Object _covered(AppState state) => state.user != null;
}

class _RootView extends StatelessWidget {
  const _RootView();
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return AnimatedSwitcher(
      duration: context.motion(WtMotion.gentle),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: state.user != null
          ? const AppShell(key: ValueKey('shell'))
          : const WelcomeScreen(key: ValueKey('welcome')),
    );
  }
}
