import 'package:flutter/material.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/screens/room_screen.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/services/playback_source.dart';
import 'package:watchto/services/stream_resolver.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';

class _Clip implements PlaybackSource {
  _Clip(this.nativeUrl);
  @override
  final String nativeUrl;
  @override
  String? get nativeAudioUrl => null;
  @override
  String? get dash => null;
  @override
  List<String> get qualities => const ['Auto', '1080p'];
  @override
  void release() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OfflineResolver extends StreamResolver {
  _OfflineResolver(this.clip);
  final String clip;
  @override
  Future<PlaybackSource> resolve(
    VideoItem video, {
    required String quality,
    bool? windowsHls,
  }) async => _Clip(clip);
}

class BenchmarkRoom extends AppState {
  BenchmarkRoom(UiExperience theme, LivingTier? tier, String media, String clip)
    : _resolver = media == 'none' ? null : _OfflineResolver(clip) {
    if (backendReady) throw StateError('Benchmark requires an offline backend');
    setDisplayName('Benchmark');
    appearance.update(experience: theme);
    appearance.selectLivingTier(tier);
    final room = MockService().featuredRoom()
      ..isPublic = false
      ..hostId = user!.id
      ..positionMs = 0
      ..volume = 0
      ..loopEnabled = true
      ..playing = media == 'playing'
      ..video = const VideoItem(
        id: 'fixture',
        title: 'Private test video',
        channel: 'Offline',
        durationSec: 60,
        posterSeed: 'benchmark',
      );
    openRoom(room);
  }

  final StreamResolver? _resolver;
  @override
  StreamResolver? get resolver => _resolver;

  Widget app(NavigatorObserver observer) => AppScope(
    state: this,
    child: MaterialApp(
      navigatorObservers: [observer],
      themeAnimationDuration: Duration.zero,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: appearance.night ? AppTheme.soulNight() : AppTheme.dark(),
      themeMode: appearance.prism ? ThemeMode.light : ThemeMode.dark,
      builder: (context, child) =>
          AppearanceScope(appearance: appearance, child: child!),
      home: const RoomScreen(),
    ),
  );
}
