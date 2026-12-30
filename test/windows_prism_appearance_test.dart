import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/soul_night/appearance.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Windows restores optional Prism without changing legacy defaults',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      SharedPreferences.setMockInitialValues({});
      final fresh = AppearanceController();
      addTearDown(fresh.dispose);
      expect(fresh.experience, UiExperience.soulNight);
      SharedPreferences.setMockInitialValues({
        AppearanceController.preferenceKey: jsonEncode({
          'experience': 'prismGlass',
          'brightness': 'light',
        }),
      });
      final restored = AppearanceController();
      addTearDown(restored.dispose);
      restored.restore(await SharedPreferences.getInstance());
      expect(restored.experience.name, 'prismGlass');
      expect(restored.brightness, ThemeMode.light);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final android = AppearanceController();
      addTearDown(android.dispose);
      expect(android.experience, UiExperience.classic);
    },
  );
}
