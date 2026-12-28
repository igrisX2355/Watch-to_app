import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/utils.dart' show isWindowsDesktop;

enum UiExperience { classic, soulNight }

enum SoulMotion { reduced, balanced, full }

enum SoulFeature {
  animations('Soul animations', Icons.motion_photos_on_outlined),
  winter('Winter magic', Icons.ac_unit),
  stars('Animated stars', Icons.star_outline),
  lighting('Video-responsive lighting', Icons.gradient),
  companion('Soul companion', Icons.cruelty_free_outlined),
  avatars('Animated avatars', Icons.face_outlined),
  reactions('Special reaction effects', Icons.celebration_outlined);

  const SoulFeature(this.label, this.icon);
  final String label;
  final IconData icon;
}

class AppearanceController extends ChangeNotifier {
  static const preferenceKey = 'appearance.v1';
  UiExperience experience =
      isWindowsDesktop ? UiExperience.soulNight : UiExperience.classic;
  ThemeMode brightness = ThemeMode.dark;
  SoulMotion motion = SoulMotion.balanced;
  double intensity = .7;
  bool dockRight = false;
  final _disabled = <SoulFeature>{};
  bool get night => experience == UiExperience.soulNight;
  bool enabled(SoulFeature feature) => !_disabled.contains(feature);

  void restore(SharedPreferences preferences) {
    try {
      final raw = preferences.getString(preferenceKey);
      if (raw == null) return;
      final data = jsonDecode(raw);
      if (data is! Map) return;
      experience =
          UiExperience.values.asNameMap()[data['experience']] ??
          UiExperience.classic;
      brightness =
          ThemeMode.values.asNameMap()[data['brightness']] ?? ThemeMode.dark;
      motion =
          SoulMotion.values.asNameMap()[data['motion']] ?? SoulMotion.balanced;
      dockRight = data['dockRight'] == true;
      final level = data['intensity'];
      if (level is num) intensity = level.toDouble().clamp(0, 1);
      final disabled = data['disabled'];
      _disabled.clear();
      if (disabled is List) {
        _disabled.addAll(
          SoulFeature.values.where(
            (feature) => disabled.contains(feature.name),
          ),
        );
      }
      notifyListeners();
    } on FormatException {
      return;
    }
  }

  void update({
    UiExperience? experience,
    ThemeMode? brightness,
    SoulMotion? motion,
    double? intensity,
    bool? dockRight,
    SoulFeature? toggle,
    bool reset = false,
  }) {
    this.experience = experience ?? this.experience;
    this.brightness = brightness ?? this.brightness;
    this.motion = reset ? SoulMotion.balanced : motion ?? this.motion;
    this.intensity = reset ? .7 : intensity ?? this.intensity;
    this.dockRight = reset ? false : dockRight ?? this.dockRight;
    if (reset) _disabled.clear();
    if (toggle != null && !_disabled.add(toggle)) _disabled.remove(toggle);
    notifyListeners();
    unawaited(_save());
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        preferenceKey,
        jsonEncode({
          'experience': experience.name,
          'brightness': brightness.name,
          'motion': motion.name,
          'intensity': intensity,
          'dockRight': dockRight,
          'disabled': _disabled.map((feature) => feature.name).toList(),
        }),
      );
    } catch (error) {
      debugPrint('Could not persist appearance: $error');
    }
  }
}

class AppearanceScope extends InheritedNotifier<AppearanceController> {
  const AppearanceScope({
    super.key,
    required AppearanceController appearance,
    required super.child,
  }) : super(notifier: appearance);
}

extension SoulMotionPolicy on BuildContext {
  AppearanceController? get appearance =>
      dependOnInheritedWidgetOfExactType<AppearanceScope>()?.notifier;
  bool get soulNight => appearance?.night ?? false;
  bool get soulStill =>
      MediaQuery.disableAnimationsOf(this) ||
      appearance?.motion == SoulMotion.reduced;
  bool get animateSouls =>
      !soulStill && appearance?.enabled(SoulFeature.animations) == true;
}
