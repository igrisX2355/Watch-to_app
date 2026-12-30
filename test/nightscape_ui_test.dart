import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/app.dart';
import 'package:watchto/models/models.dart';

import 'support/windows_prism_fonts.dart';

import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/living_stage.dart';
import 'package:watchto/soul_night/lobby.dart' show NightDock;
import 'package:watchto/soul_night/nightscape_world.dart';
import 'package:watchto/soul_night/obsidian.dart';
import 'package:watchto/soul_night/prism_lobby.dart';
import 'package:watchto/soul_night/prism_presence.dart';
import 'package:watchto/state/app_state.dart';

const _root = ValueKey('nightscape-app');
Finder _destination(String label) =>
    find.descendant(of: find.byType(PrismDock), matching: find.text(label));

Future<AppearanceController> _boot(
  WidgetTester tester,
  Size size, {
  double scale = 1,
}) async {
  SharedPreferences.setMockInitialValues({
    'displayName': 'Meera',
    AppearanceController.preferenceKey: jsonEncode({
      'experience': 'nightscape',
      'nightscapeTier': 'rich',
      'livingTier': 'performance',
    }),
  });
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    const RepaintBoundary(key: _root, child: WatchtoApp()),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 90));
  await tester.pump();
  return tester.widget<AppScope>(find.byType(AppScope)).notifier!.appearance;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final file = File('/system/fonts/Roboto-Regular.ttf');
    if (!file.existsSync()) return;
    final bytes = ByteData.sublistView(file.readAsBytesSync());
    for (final family in ['Roboto', 'Segoe UI', 'serif']) {
      await (FontLoader(family)..addFont(Future.value(bytes))).load();
    }
  });

  test('orbit reuses geometry, responds to camera and light, and sorts bounded triangles', () {
    for (final tier in LivingTier.values) {
      final mesh = ObsidianMesh(tier)..project(0, Offset.zero, 0);
      final buffer = mesh.positions;
      final initial = buffer.toList();
      final colors = mesh.colors.toList();
      mesh.project(1.33, const Offset(-1, 1), 1);
      expect(mesh.positions, same(buffer));
      expect(mesh.positions, isNot(orderedEquals(initial)));
      expect(mesh.colors, isNot(orderedEquals(colors)));
      expect(mesh.positions.every((value) => value.isFinite), isTrue);
      expect(mesh.depth.any((value) => value < 0), isTrue);
      expect(mesh.depth.any((value) => value > 0), isTrue);
      expect(mesh.indices.every((index) => index < mesh.colors.length), isTrue);
      expect(mesh.indices.toSet(), hasLength(mesh.colors.length));
    }
  });

  windowsPrismTestWidgets(
    'arrival accepts input, keyboard resize and rapid navigation preserve search',
    (tester) async {
      final appearance = await _boot(tester, const Size(390, 900));
      expect(appearance.nightscape, isTrue);
      final world = tester.element(find.byType(NightscapeWorld));
      expect(Theme.of(world).brightness, Brightness.dark);
      final stage = LivingStage.of(world)!;
      expect(stage.running, isTrue);
      expect(stage.tier, LivingTier.rich);
      await tester.tap(find.text('Search YouTube videos or paste a link'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.enterText(find.byType(TextField).first, 'orbit');
      tester.view.viewInsets = const FakeViewPadding(bottom: 285);
      await tester.pump();
      tester.view.resetViewInsets();
      await tester.pump();
      for (final label in ['Rooms', 'Home', 'Settings', 'Discover']) {
        await tester.tap(_destination(label));
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(find.text('orbit'), findsOneWidget);
      expect(LivingStage.of(world), same(stage));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      expect(stage.running, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  windowsPrismTestWidgets(
    'keyboard wraps the four Nightscape tabs and remaps rooms and settings',
    (tester) async {
      final appearance = await _boot(tester, const Size(1350, 860));
      PrismDock dock() => tester.widget<PrismDock>(find.byType(PrismDock));
      await tester.tap(_destination('Rooms'));
      await tester.pump();
      expect(dock().index, 2);
      appearance.update(experience: UiExperience.prismGlass);
      await tester.pump();
      expect(dock().index, 1);
      appearance.update(experience: UiExperience.nightscape);
      await tester.pump();
      expect(dock().index, 2);
      dock().focusNodes![2].requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pump();
      expect(dock().index, 3);
      expect(dock().focusNodes![3].hasFocus, isTrue);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(dock().index, 0);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(dock().index, 3);
      await tester.pump(const Duration(milliseconds: 550));
      expect(dock().index, 3);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  windowsPrismTestWidgets(
    'constellation opens Rooms and Soul Night retains its Discovery tab',
    (tester) async {
      final appearance = await _boot(tester, const Size(1100, 900));
      int tab() => tester.widget<PrismDock>(find.byType(PrismDock)).index;
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.byTooltip('Open rooms'));
      await tester.pump();
      expect(tab(), 2);
      await tester.tap(_destination('Discover'));
      await tester.pump();
      expect(tab(), 1);
      appearance.update(experience: UiExperience.soulNight);
      await tester.pump();
      expect(tester.widget<NightDock>(find.byType(NightDock)).index, 1);
      appearance.update(experience: UiExperience.nightscape);
      await tester.pump();
      expect(tab(), 1);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [320.0, 768.0, 1440.0]) {
    windowsPrismTestWidgets(
      'Nightscape layout at $width, large text and live theme change',
      (tester) async {
        final appearance = await _boot(tester, Size(width, 900), scale: 2);
        expect(find.text('Stay a little closer.'), findsOneWidget);
        expect(find.byType(ObsidianOrbit), findsOneWidget);
        expect(find.byType(NightscapeSoul), findsWidgets);
        await tester.tap(_destination('Settings'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        expect(find.text('Make room for you.'), findsOneWidget);
        tester.view.physicalSize = const Size(920, 405);
        await tester.pump();
        appearance.update(experience: UiExperience.prismGlass);
        await tester.pump();
        expect(_destination('Style'), findsOneWidget);
        expect(find.byType(NightscapeWorld), findsNothing);
        expect(appearance.livingTier, LivingTier.performance);
        appearance.update(experience: UiExperience.nightscape);
        await tester.pump();
        expect(appearance.livingTier, LivingTier.rich);
        expect(find.text('Make room for you.'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
      },
    );
  }

  windowsPrismTestWidgets(
    'speaking level and mute reach the same soul without replacing it',
    (tester) async {
      final appearance = AppearanceController()
        ..update(experience: UiExperience.nightscape);
      addTearDown(appearance.dispose);
      Future<void> show(bool speaking) => tester.pumpWidget(
        MaterialApp(
          home: AppearanceScope(
            appearance: appearance,
            child: LivingStage(
              child: Center(
                child: PrismPresence(
                  name: 'Lumi',
                  seed: 'aurora',
                  status: 'online',
                  speaking: speaking,
                  participant: Participant(
                    id: 'lumi',
                    name: 'Lumi',
                    avatarSeed: 'aurora',
                    role: Role.member,
                  )..level = .72,
                ),
              ),
            ),
          ),
        ),
      );
      await show(true);
      final avatar = find.byType(NightscapeSoul);
      final identity = tester.state(avatar);
      expect(tester.widget<NightscapeSoul>(avatar).level, .72);
      expect(tester.widget<NightscapeSoul>(avatar).speaking, isTrue);
      await show(false);
      expect(tester.state(avatar), same(identity));
      expect(tester.widget<NightscapeSoul>(avatar).level, 0);
      expect(tester.widget<NightscapeSoul>(avatar).speaking, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets('capture real Nightscape home and settings', (
    tester,
  ) async {
    NightscapeWorld.resetCapture(meteorSeed: 823);
    addTearDown(NightscapeWorld.resetCapture);
    await _boot(tester, const Size(440, 960));
    for (final page in ['Home', 'Settings']) {
      await tester.tap(_destination(page));
      for (var frame = 0; frame < 14; frame++) {
        await tester.pump(const Duration(milliseconds: 65));
      }
      await expectLater(
        find.byKey(_root),
        matchesGoldenFile('../build/living/night-$page.png'),
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !const bool.fromEnvironment('NIGHT_CAPTURE'));
}
