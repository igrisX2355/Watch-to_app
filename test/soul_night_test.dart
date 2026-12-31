import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/app.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/screens/room_screen.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/celebrations.dart';
import 'package:watchto/soul_night/sky.dart';
import 'package:watchto/soul_night/souls.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';
import 'package:watchto/widgets/room_video_surface.dart';
import 'package:watchto/widgets/share_stage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final path = Platform.isWindows
        ? '${Platform.environment['WINDIR']}/Fonts/segoeui.ttf'
        : '/system/fonts/Roboto-Regular.ttf';
    final font = File(path);
    if (font.existsSync()) {
      await (FontLoader('Segoe UI')..addFont(
            Future.value(ByteData.sublistView(font.readAsBytesSync())),
          ))
          .load();
    }
  });
  const capture = bool.fromEnvironment('WATCHTO_RENDER_SOUL');
  const frame = ValueKey('soul-review');
  final pip = find.byKey(const ValueKey('pip-flight'));
  var fontsLoaded = false;

  Future<void> shot(WidgetTester tester, String name) async {
    if (!capture) return;
    await expectLater(
      find.byKey(frame),
      matchesGoldenFile('${Directory.systemTemp.path}/soul-$name.png'),
    );
  }

  Future<void> setup(WidgetTester tester, Size size) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    if (capture && !fontsLoaded) {
      fontsLoaded = true;
      for (final family in ['Roboto-Regular', 'NotoColorEmoji']) {
        final file = File('/system/fonts/$family.ttf');
        if (file.existsSync()) {
          await (FontLoader(family.split('-').first)..addFont(
                Future.value(ByteData.sublistView(file.readAsBytesSync())),
              ))
              .load();
        }
      }
    }
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 520));
    await tester.pump();
    expect(tester.takeException(), isNull);
  }

  Future<AppState> room(
    WidgetTester tester, {
    bool reduced = false,
    Size size = const Size(390, 844),
  }) async {
    await setup(tester, size);
    final state = AppState()..setDisplayName('Meera', avatar: 'orbit2');
    addTearDown(state.dispose);
    state.appearance.update(experience: UiExperience.soulNight);
    state.openRoom(MockService().featuredRoom()..playing = false);
    await tester.pumpWidget(
      RepaintBoundary(
        key: frame,
        child: AppScope(
          state: state,
          child: AppearanceScope(
            appearance: state.appearance,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.soulNight(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: reduced),
                child: child!,
              ),
              home: const RoomScreen(),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    return state;
  }

  test('six choices never expose either companion', () {
    expect(Soul.avatars.length, 6);
    for (final (index, soul) in Soul.avatars.indexed) {
      expect(Soul.fromSeed('orbit$index', ''), soul);
    }
    for (final seed in ['', 'orbit6', 'orbit7', 'momo', 'pip', 'orbit1234']) {
      expect(Soul.avatars, contains(Soul.fromSeed(seed, 'Meera')));
    }
    expect(choreography('hello 💜'), isNull);
    expect(choreography('💜'), Dance.heart);
  });

  final heights = ValueVariant<double>({844, if (!capture) 560});
  testWidgets('welcome and profile switch experiences and remember settings', (
    tester,
  ) async {
    await setup(tester, Size(390, heights.currentValue!));
    Future<void> tapVisible(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await settle(tester);
      expect(target.hitTestable(), findsOneWidget);
      await tester.tap(target);
      await settle(tester);
    }

    await tester.pumpWidget(
      const RepaintBoundary(key: frame, child: WatchtoApp()),
    );
    await settle(tester);
    await tapVisible('Themes');
    await tapVisible('Soul Night');
    await shot(tester, 'themes');
    await tapVisible('Soul animations');
    await tapVisible('Winter magic');
    final restored = AppearanceController()
      ..restore(await SharedPreferences.getInstance());
    expect(restored.night, isTrue);
    expect(restored.enabled(SoulFeature.animations), isFalse);
    expect(restored.enabled(SoulFeature.winter), isFalse);
    await tester.binding.handlePopRoute();
    await settle(tester);
    await shot(tester, 'welcome');
    await tester.enterText(find.byType(TextField), 'Meera');
    await tapVisible('Start watching');
    await settle(tester);
    await shot(tester, 'lobby');
    await tester.tap(find.text('Profile'));
    await settle(tester);
    await shot(tester, 'profile');
    await tapVisible('Themes');
    await tapVisible('Classic');
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Profile & preferences'), findsOneWidget);
    expect(find.byType(NightSky), findsNothing);
  }, variant: heights);

  testWidgets('celebrations stay in chat while fullscreen allows barrage', (
    tester,
  ) async {
    final state = await room(tester);
    final surface = find.byType(RoomVideoSurface);
    final original = tester.state(surface);
    await shot(tester, 'chat');
    state.sendMessage('great 🎉');
    await tester.pump();
    expect(pip, findsNothing);
    state.sendMessage('🎉');
    await settle(tester);
    expect(pip, findsOneWidget);
    expect(tester.getRect(pip).overlaps(tester.getRect(surface)), isFalse);
    for (var index = 0; index < 5; index++) {
      state.sendMessage('🔥');
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(pip, findsOneWidget);
    await shot(tester, 'pip');
    await tester.tap(find.byTooltip('Fullscreen'));
    await tester.pump();
    expect(pip, findsNothing);
    expect(find.byType(NightSky), findsNothing);
    expect(find.byType(Momo), findsNothing);
    expect(find.byTooltip('Hide flying chat'), findsOneWidget);
    state.sendMessage('💜');
    await settle(tester);
    await shot(tester, 'fullscreen');
    await tester.tap(find.byTooltip('Exit fullscreen'));
    await settle(tester);
    expect(tester.state(surface), same(original));
    expect(pip, findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(pip, findsNothing);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets('Soul Night barrage survives full history on $platform', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const channel = MethodChannel('watchto/player');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final state = await room(
        tester,
        reduced: true,
        size: platform == TargetPlatform.windows
            ? const Size(1280, 720)
            : const Size(390, 844),
      );
      final active = state.activeRoom!;
      ChatMessage message(String id, String text, {bool enable = true}) =>
          ChatMessage(
            id: id,
            authorId: 'peer',
            authorName: 'Peer',
            avatarSeed: 'orbit2',
            text: text,
            time: DateTime(2026),
            showBarrage: enable,
          );
      active.messages
        ..clear()
        ..addAll(List.generate(130, (index) => message('old-$index', 'Old $index')));
      await tester.tap(find.byTooltip('Fullscreen'));
      await tester.pump();
      expect(find.text('Peer  ·  Old 129'), findsNothing);
      active.messages
        ..removeAt(0)
        ..add(message('pending-fresh', 'New message 🎉'));
      state.notifyListeners();
      await tester.pump();
      expect(find.text('Peer  ·  New message 🎉'), findsOneWidget);
      active.messages[129] = message('fresh', 'New message 🎉');
      state.notifyListeners();
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Peer  ·  New message 🎉'), findsNothing);
      active.messages.add(message('pending-failed', 'Failed message'));
      state.notifyListeners();
      await tester.pump();
      expect(find.text('Peer  ·  Failed message'), findsOneWidget);
      active.messages.removeLast();
      active.messages.add(message('pending-peer', 'Incoming message'));
      state.notifyListeners();
      await tester.pump();
      expect(find.text('Peer  ·  Failed message'), findsNothing);
      expect(find.text('Peer  ·  Incoming message'), findsOneWidget);
      await tester.tap(find.byTooltip('Hide flying chat'));
      await tester.pump();
      expect(find.byTooltip('Show flying chat'), findsOneWidget);
      await tester.tap(find.byTooltip('Exit fullscreen'));
      await tester.pump();
      await tester.tap(find.byTooltip('Fullscreen'));
      await tester.pump();
      expect(find.byTooltip('Show flying chat'), findsOneWidget);
    });
  }

  testWidgets(
    'master toggle immediately stops Pip and Momo without disabling sky',
    (tester) async {
      final state = await room(tester);
      state.sendMessage('😍');
      await settle(tester);
      expect(pip, findsOneWidget);
      state.appearance.update(toggle: SoulFeature.animations);
      await tester.pump();
      expect(pip, findsNothing);
      expect(find.byType(NightSky), findsOneWidget);
      for (final paint in tester.widgetList<CustomPaint>(
        find.byType(CustomPaint),
      )) {
        if (paint.painter case final SoulPainter painter) {
          expect(painter.clock, isNull);
        }
      }
      await tester.pump(const Duration(seconds: 3));
      state.sendMessage('🔥');
      await settle(tester);
      expect(pip, findsNothing);
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets('reduced motion and reaction toggle never launch Pip', (
    tester,
  ) async {
    final state = await room(tester, reduced: true);
    state.sendMessage('🔥');
    await tester.pump();
    expect(pip, findsNothing);
    expect(find.byKey(const ValueKey('soul-highlight')), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    state.appearance.update(toggle: SoulFeature.reactions);
    await tester.pump();
    state.sendMessage('🔥');
    await tester.pump();
    expect(find.byKey(const ValueKey('soul-highlight')), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets(
    'social dock keeps draft and playback through resize and switching',
    (tester) async {
      final state = await room(tester);
      final surface = find.byType(RoomVideoSurface);
      final original = tester.state(surface);
      await tester.enterText(find.byType(TextField), 'Still here');
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await settle(tester);
      expect(find.byTooltip('Send').hitTestable(), findsOneWidget);
      tester.view.resetViewInsets();
      for (final size in [
        const Size(320, 568),
        const Size(844, 390),
        const Size(1024, 660),
        const Size(1440, 900),
      ]) {
        tester.view.physicalSize = size;
        await settle(tester);
        expect(tester.state(surface), same(original));
        await shot(tester, 'room-${size.width.toInt()}');
        for (final tab in ['Voice', 'People', 'Queue', 'Chat']) {
          await tester.tap(find.text(tab).first);
          await settle(tester);
        }
      }
      state.appearance.update(experience: UiExperience.classic);
      await settle(tester);
      expect(tester.state(surface), same(original));
      state.appearance.update(experience: UiExperience.soulNight);
      await settle(tester);
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      expect(state.activeRoom!.messages.last.text, 'Still here');
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets('screen sharing drops floating reactions while fullscreen', (
    tester,
  ) async {
    final state = await room(tester);
    final active = state.activeRoom!;
    Future<void> share(bool fullscreen) => tester.pumpWidget(
      AppScope(
        state: state,
        child: AppearanceScope(
          appearance: state.appearance,
          child: MaterialApp(
            home: Scaffold(
              body: ShareStage(
                room: active,
                fullscreen: fullscreen,
                toggleFullscreen: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await share(false);
    state.floating.add('🎉');
    await settle(tester);
    expect(find.text('🎉'), findsOneWidget);
    await share(true);
    state.floating.add('🔥');
    await settle(tester);
    await share(false);
    expect(find.text('🎉'), findsNothing);
    expect(find.text('🔥'), findsNothing);
  });
}
