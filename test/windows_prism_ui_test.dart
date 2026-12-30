import 'support/windows_prism_fonts.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/app.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/prism_widgets.dart';
import 'package:watchto/soul_night/themes.dart';
import 'package:watchto/soul_night/v2_tokens.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/tokens.dart';
import 'package:watchto/widgets/room_video_surface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadWindowsPrismFonts);
  Future<void> boot(
    WidgetTester tester, {
    double width = 390,
    double scale = 1,
    double height = 900,
    Duration settle = const Duration(seconds: 2),
    bool reduced = false,
  }) async {
    SharedPreferences.setMockInitialValues({
      'displayName': 'Meera',
      AppearanceController.preferenceKey: jsonEncode({
        'experience': 'prismGlass',
        'prismMotion': reduced ? 'reduced' : 'balanced',
      }),
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, height);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      const RepaintBoundary(
        key: ValueKey('prism-capture'),
        child: WatchtoApp(),
      ),
    );
    await tester.pump();
    await tester.pump(settle);
    await tester.pump();
  }

  windowsPrismTestWidgets(
    'existing theme entry selects Prism and restores after restart',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const WatchtoApp());
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Themes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Prism Glass'));
      await tester.pumpAndSettle();
      expect(find.byType(PrismSheet), findsOneWidget);
      expect(tester.takeException(), isNull);
      final state = tester.widget<AppScope>(find.byType(AppScope)).notifier!;
      expect(state.appearance.prism, isTrue);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(const WatchtoApp());
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester
            .widget<AppScope>(find.byType(AppScope))
            .notifier!
            .appearance
            .prism,
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  windowsPrismTestWidgets(
    'Prism uses bounded blur and honors OS accessibility overrides',
    (tester) async {
      await boot(tester);
      expect(find.byType(BackdropFilter), findsNWidgets(2));
      final context = tester.element(find.text('GOOD'));
      showThemes(context);
      await tester.pumpAndSettle();
      expect(find.byType(PrismSheet), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNWidgets(2));
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(
            disableAnimations: true,
            highContrast: true,
          );
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsNothing);
      await tester.tap(find.text('Style'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Reduced motion'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      final motion = tester.widget<SwitchListTile>(
        find.byKey(const ValueKey('prism-reduced-motion')),
      );
      expect(motion.value, isTrue);
      expect(motion.onChanged, isNull);
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  windowsPrismTestWidgets('optional local rendered app inspection', (
    tester,
  ) async {
    final font = File('/system/fonts/Roboto-Regular.ttf');
    if (font.existsSync()) {
      await (FontLoader('Roboto')..addFont(
            Future.value(ByteData.sublistView(font.readAsBytesSync())),
          ))
          .load();
    }
    await boot(tester, width: 480, height: 1100);
    await expectLater(
      find.byKey(const ValueKey('prism-capture')),
      matchesGoldenFile('../build/task-14/prism-home.png'),
    );
    await tester.tap(find.text('Style'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byKey(const ValueKey('prism-capture')),
      matchesGoldenFile('../build/task-14/prism-settings.png'),
    );
  }, skip: !const bool.fromEnvironment('PRISM_CAPTURE'));

  for (final width in [320.0, 390.0, 768.0, 1024.0, 1440.0]) {
    for (final scale in [1.0, 2.0]) {
      windowsPrismTestWidgets('Prism layout $width at text $scale', (
        tester,
      ) async {
        await boot(tester, width: width, scale: scale);
        expect(find.text('GOOD'), findsOneWidget);
        expect(find.byType(PrismSculpture), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Style'));
        await tester.pumpAndSettle();
        expect(find.text('MAKE IT'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Readability'),
          300,
          scrollable: find.byType(Scrollable).last,
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const ValueKey('prism-readability')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }

  windowsPrismTestWidgets(
    'actual create join rooms style and theme return paths',
    (tester) async {
      await boot(tester);
      await tester.scrollUntilVisible(find.text('Create a room'), 250);
      await tester.tap(find.text('Create a room'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsWidgets);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Join with code'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsWidgets);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rooms').last);
      await tester.pumpAndSettle();
      expect(find.text('YOUR ROOMS'), findsOneWidget);
      await tester.tap(find.text('Style'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Classic').last,
        250,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Classic').last);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Profile & preferences'), findsOneWidget);
      final preferences = await SharedPreferences.getInstance();
      expect(
        (AppearanceController()..restore(preferences)).experience,
        UiExperience.classic,
      );
      expect(tester.takeException(), isNull);
    },
  );

  windowsPrismTestWidgets('Prism focus, touch targets and semantics', (
    tester,
  ) async {
    await boot(tester, reduced: true);
    final semantics = tester.ensureSemantics();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, isNotNull);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  windowsPrismTestWidgets('scrolling away stops the lobby reveal immediately', (
    tester,
  ) async {
    await boot(tester, settle: const Duration(milliseconds: 40));
    expect(tester.hasRunningAnimations, isTrue);
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    scroll.position.jumpTo(500);
    await tester.pump();
    final mode = tester
        .element(find.byType(PrismReveal))
        .findAncestorWidgetOfExactType<TickerMode>()!;
    expect(mode.enabled, isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  windowsPrismTestWidgets(
    'Prism room entry keeps the existing room and player path',
    (tester) async {
      await boot(tester);
      final state = tester.widget<AppScope>(find.byType(AppScope)).notifier!;
      final room = state.rooms.first..playing = false;
      final video = room.video;
      await tester.scrollUntilVisible(find.text('Enter room'), 250);
      await tester.tap(find.text('Enter room'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(state.activeRoom, same(room));
      expect(state.activeRoom!.video, same(video));
      expect(find.byType(RoomVideoSurface), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  windowsPrismTestWidgets(
    'bounded finite reveal stops offscreen, background and disposed',
    (tester) async {
      final appearance = AppearanceController()
        ..update(experience: UiExperience.prismGlass);
      addTearDown(appearance.dispose);
      var enabled = true;
      var generation = 0;
      late StateSetter update;
      await tester.pumpWidget(
        AppearanceScope(
          appearance: appearance,
          child: MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return TickerMode(
                  enabled: enabled,
                  child: PrismReveal(
                    key: ValueKey(generation),
                    child: const Text('bounded'),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      update(() => generation++);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isTrue);
      update(() => enabled = false);
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      update(() => enabled = true);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 1));
      appearance.update(prismMotion: SoulMotion.reduced);
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  test('effect tier budgets are explicit', () {
    const reduced = PrismEffects(motion: SoulMotion.reduced, solid: false);
    const balanced = PrismEffects(motion: SoulMotion.balanced, solid: false);
    const full = PrismEffects(motion: SoulMotion.full, solid: false);
    expect(reduced.maxConcurrentControllers, 0);
    expect(reduced.blurSigma, 0);
    expect(balanced.maxBackdropLayers, 2);
    expect(balanced.blurSigma, 8);
    expect(full.blurSigma, 12);
    expect(full.maxDecorativeLayers, 5);
  });

  windowsPrismTestWidgets(
    'Prism reduced motion reaches shared route and sheet policy only when selected',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appearance = AppearanceController()
        ..update(
          experience: UiExperience.prismGlass,
          prismMotion: SoulMotion.reduced,
        );
      addTearDown(appearance.dispose);
      var reduceMotion = false;
      Duration? duration;
      await tester.pumpWidget(
        MaterialApp(
          home: AppearanceScope(
            appearance: appearance,
            child: Builder(
              builder: (context) {
                reduceMotion = context.reduceMotion;
                duration = context.motion(WtMotion.gentle);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      expect(reduceMotion, isTrue);
      expect(duration, Duration.zero);
      appearance.update(experience: UiExperience.classic);
      await tester.pump();
      expect(reduceMotion, isFalse);
      expect(duration, WtMotion.gentle);
    },
  );

  windowsPrismTestWidgets(
    'Prism buttons activate from keyboard and expose focus',
    (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      var activations = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: PrismAction(
                label: 'Keyboard action',
                focusNode: focus,
                primary: true,
                onPressed: () => activations++,
              ),
            ),
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();
      expect(focus.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(activations, 1);
      final style = tester.widget<TextButton>(find.byType(TextButton)).style!;
      final foreground = style.foregroundColor!.resolve({WidgetState.pressed})!;
      final background = Color.alphaBlend(
        style.overlayColor!.resolve({WidgetState.pressed})!,
        style.backgroundColor!.resolve({WidgetState.pressed})!,
      );
      expect(
        (foreground.computeLuminance() + .05) /
            (background.computeLuminance() + .05),
        greaterThanOrEqualTo(4.5),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
