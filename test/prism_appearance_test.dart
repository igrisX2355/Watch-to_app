import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/soul_night/appearance.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Prism is optional and preserves existing defaults and names', () {
    final appearance = AppearanceController();
    addTearDown(appearance.dispose);
    expect(appearance.experience, UiExperience.soulNight);
    expect(appearance.brightness, ThemeMode.dark);
    expect(UiExperience.values.map((value) => value.name), [
      'classic',
      'soulNight',
      'prismGlass',
      'nightscape',
    ]);
    expect(appearance.prismReadability, isFalse);
    expect(appearance.prismMotion, SoulMotion.balanced);
  });

  test(
    'Prism persists independently without rewriting Soul controls',
    () async {
      final preferences = await SharedPreferences.getInstance();
      final appearance = AppearanceController()
        ..update(
          motion: SoulMotion.full,
          intensity: .3,
          toggle: SoulFeature.winter,
        )
        ..update(
          experience: UiExperience.prismGlass,
          prismMotion: SoulMotion.reduced,
          prismReadability: true,
        );
      addTearDown(appearance.dispose);
      await Future<void>.delayed(Duration.zero);
      final restored = AppearanceController()..restore(preferences);
      addTearDown(restored.dispose);
      expect(restored.prism, isTrue);
      expect(restored.night, isFalse);
      expect(restored.prismMotion, SoulMotion.reduced);
      expect(restored.prismReadability, isTrue);
      expect(restored.motion, SoulMotion.full);
      expect(restored.intensity, .3);
      expect(restored.enabled(SoulFeature.winter), isFalse);
      restored.update(experience: UiExperience.soulNight);
      expect(restored.night, isTrue);
      expect(restored.motion, SoulMotion.full);
    },
  );

  test('legacy and unknown preferences retain the original fallback', () async {
    final preferences = await SharedPreferences.getInstance();
    for (final name in ['classic', 'soulNight', 'futureTheme']) {
      await preferences.setString(
        AppearanceController.preferenceKey,
        jsonEncode({
          'experience': name,
          'brightness': 'light',
          'motion': 'full',
        }),
      );
      final appearance = AppearanceController()..restore(preferences);
      expect(
        appearance.experience,
        name == 'classic' ? UiExperience.classic : UiExperience.soulNight,
      );
      expect(appearance.brightness, ThemeMode.light);
      expect(appearance.motion, SoulMotion.full);
      expect(appearance.prismMotion, SoulMotion.balanced);
      appearance.dispose();
    }
  });
}
