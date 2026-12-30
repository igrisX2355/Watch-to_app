import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/nightscape_world.dart';
import 'package:watchto/soul_night/prism_widgets.dart';
import 'package:watchto/soul_night/themes.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';

const avatarKey = ValueKey('selection-avatar');

Future<void> advanceFrames(WidgetTester tester) async {
  await tester.pump();
  for (var frame = 0; frame < 12; frame++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<AppState> mountAppearance(
  WidgetTester tester,
  SharedPreferences preferences,
) async {
  final state = AppState(youtube: null);
  state.appearance.restore(preferences);

  await tester.pumpWidget(
    AppScope(
      state: state,
      child: MaterialApp(
        theme: AppTheme.dark(),
        builder: (context, child) =>
            AppearanceScope(appearance: state.appearance, child: child!),
        home: const Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                ThemeEntry(room: true),
                PrismAvatar(
                  key: avatarKey,
                  name: 'Meera',
                  seed: 'nova',
                  size: 64,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  await tester.pump();
  return state;
}

Future<void> unmountAppearance(WidgetTester tester, AppState state) async {
  await tester.pumpWidget(const SizedBox.shrink());
  state.dispose();
  await tester.pump(const Duration(seconds: 1));
}

Finder appearanceSubtitle(String label) =>
    find.descendant(of: find.byType(ThemeEntry), matching: find.text(label));

Finder selectedSoul() => find.descendant(
  of: find.byKey(avatarKey),
  matching: find.byType(NightscapeSoul),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Selecting Nightscape through the theme sheet survives a fresh app state',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1080, 1400);
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({
        AppearanceController.preferenceKey: jsonEncode({
          'experience': 'classic',
          'prismMotion': 'full',
          'prismReadability': true,
          'brightness': 'light',
          'intensity': 0.43,
        }),
      });

      final preferences = await SharedPreferences.getInstance();
      final original = await mountAppearance(tester, preferences);

      expect(original.appearance.experience, UiExperience.classic);
      expect(appearanceSubtitle('Classic'), findsOneWidget);
      expect(selectedSoul(), findsNothing);

      await tester.tap(find.text('My appearance'));
      await advanceFrames(tester);

      final choice = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Soul Nightscape'),
      );

      expect(choice, findsOneWidget);
      await tester.ensureVisible(choice);
      await tester.pump();
      await tester.tap(choice);
      await advanceFrames(tester);

      expect(original.appearance.experience, UiExperience.nightscape);
      expect(original.appearance.nightscape, isTrue);
      expect(original.appearance.prism, isFalse);
      expect(original.appearance.livingTier, isNull);
      expect(original.appearance.prismReadability, isFalse);

      if (find.byType(BottomSheet).evaluate().isNotEmpty) {
        Navigator.of(tester.element(find.byType(BottomSheet).first)).pop();
        await advanceFrames(tester);
      }

      expect(appearanceSubtitle('Soul Nightscape'), findsOneWidget);
      expect(selectedSoul(), findsOneWidget);
      expect(tester.widget<NightscapeSoul>(selectedSoul()).identity, 'nova');

      original.appearance.selectLivingTier(LivingTier.performance);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await preferences.reload();

      final saved = jsonDecode(
        preferences.getString(AppearanceController.preferenceKey)!,
      ) as Map<String, dynamic>;

      expect(saved['experience'], 'nightscape');
      expect(saved['nightscapeTier'], 'performance');
      expect(saved['livingTier'], 'rich');
      expect(saved['prismReadability'], isTrue);
      expect(saved['intensity'], closeTo(0.43, 0.001));

      await unmountAppearance(tester, original);
      await preferences.reload();

      final restored = await mountAppearance(tester, preferences);

      expect(restored.appearance, isNot(same(original.appearance)));
      expect(restored.appearance.experience, UiExperience.nightscape);
      expect(restored.appearance.livingTier, LivingTier.performance);
      expect(restored.appearance.prismReadability, isFalse);
      expect(restored.appearance.brightness, ThemeMode.light);
      expect(restored.appearance.intensity, closeTo(0.43, 0.001));
      expect(appearanceSubtitle('Soul Nightscape'), findsOneWidget);
      expect(selectedSoul(), findsOneWidget);

      restored.appearance.update(experience: UiExperience.prismGlass);
      await tester.pump();

      expect(restored.appearance.livingTier, LivingTier.rich);
      expect(restored.appearance.prismMotion, SoulMotion.full);
      expect(restored.appearance.prismReadability, isTrue);
      expect(appearanceSubtitle('Prism Glass'), findsOneWidget);
      expect(selectedSoul(), findsNothing);

      restored.appearance.update(experience: UiExperience.nightscape);
      await tester.pump();

      expect(restored.appearance.livingTier, LivingTier.performance);
      expect(restored.appearance.prismReadability, isFalse);
      expect(selectedSoul(), findsOneWidget);

      await unmountAppearance(tester, restored);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Rapid theme changes persist independent quality and readability settings',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final original = await mountAppearance(tester, preferences);
      final appearance = original.appearance;

      appearance.update(
        experience: UiExperience.prismGlass,
        prismReadability: false,
      );
      appearance.selectLivingTier(LivingTier.ultra);

      appearance.update(
        experience: UiExperience.nightscape,
        prismReadability: true,
      );
      appearance.selectLivingTier(LivingTier.reduced);

      for (var cycle = 0; cycle < 5; cycle++) {
        appearance.update(experience: UiExperience.prismGlass);
        expect(appearance.livingTier, LivingTier.ultra);
        expect(appearance.prismReadability, isFalse);

        appearance.update(experience: UiExperience.nightscape);
        expect(appearance.livingTier, LivingTier.reduced);
        expect(appearance.prismReadability, isTrue);
      }

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(appearanceSubtitle('Soul Nightscape'), findsOneWidget);
      expect(selectedSoul(), findsOneWidget);

      await preferences.reload();
      await unmountAppearance(tester, original);

      final restored = await mountAppearance(tester, preferences);

      expect(restored.appearance.nightscape, isTrue);
      expect(restored.appearance.livingTier, LivingTier.reduced);
      expect(restored.appearance.prismMotion, SoulMotion.reduced);
      expect(restored.appearance.prismReadability, isTrue);

      restored.appearance.selectLivingTier(null);
      restored.appearance.update(prismReadability: false);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await preferences.reload();

      final saved = jsonDecode(
        preferences.getString(AppearanceController.preferenceKey)!,
      ) as Map<String, dynamic>;

      expect(saved['experience'], 'nightscape');
      expect(saved.containsKey('nightscapeTier'), isFalse);
      expect(saved.containsKey('nightscapeReadability'), isFalse);
      expect(saved['livingTier'], 'ultra');
      expect(saved['prismReadability'], isFalse);

      await unmountAppearance(tester, restored);

      final finalState = await mountAppearance(tester, preferences);

      expect(finalState.appearance.nightscape, isTrue);
      expect(finalState.appearance.livingTier, isNull);
      expect(finalState.appearance.prismReadability, isFalse);

      finalState.appearance.update(experience: UiExperience.prismGlass);
      await tester.pump();

      expect(finalState.appearance.livingTier, LivingTier.ultra);
      expect(finalState.appearance.prismMotion, SoulMotion.full);
      expect(selectedSoul(), findsNothing);

      await unmountAppearance(tester, finalState);
      expect(tester.takeException(), isNull);
    },
  );
}
