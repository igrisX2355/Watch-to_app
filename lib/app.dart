import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'utils/utils.dart' show isWindowsDesktop;
import 'theme/app_theme.dart';
import 'theme/tokens.dart';
import 'widgets/wordmark.dart';
import 'state/app_state.dart';
import 'services/yt_service.dart';
import 'screens/welcome_screen.dart';
import 'screens/app_shell.dart';
import 'soul_night/appearance.dart';
import 'widgets/windows_diagnostics.dart';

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
    _state.appearance.addListener(_updateTheme);
    _restore();
  }

  ThemeMode _theme = ThemeMode.dark;
  late bool _night = _state.appearance.night;
  late bool _prism = _state.appearance.prism;
  late bool _nightscape = _state.appearance.nightscape;

  void _updateTheme() {
    if (_theme != _state.themeMode ||
        _night != _state.appearance.night ||
        _prism != _state.appearance.prism ||
        _nightscape != _state.appearance.nightscape) {
      setState(() {
        _theme = _state.themeMode;
        _night = _state.appearance.night;
        _prism = _state.appearance.prism;
        _nightscape = _state.appearance.nightscape;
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
        title: isWindowsDesktop ? 'Soul Watch' : 'Watchto',
        themeAnimationDuration: Duration.zero,
        debugShowCheckedModeBanner: false,
        theme: _prism ? AppTheme.prismGlass() : AppTheme.light(),
        darkTheme: _night ? AppTheme.soulNight() : AppTheme.dark(),
        themeMode: _prism ? ThemeMode.light : _night || _nightscape ? ThemeMode.dark : _theme,
        builder: (context, child) =>
            AppearanceScope(appearance: _state.appearance,
              child: WindowsDiagnosticsOverlay(media: _state.media,
                canTestPlayback: () => _state.activeRoom == null, child: child!)),
        home: _loaded
            ? const _ShellVisibility()
            : const Scaffold(
                body: Center(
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
