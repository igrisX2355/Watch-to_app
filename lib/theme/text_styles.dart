import 'package:flutter/material.dart';

import 'tokens.dart';

/// Type scale from docs/design-system.md §2.
class WtType {
  final TextStyle displayXl;
  final TextStyle display;
  final TextStyle h1;
  final TextStyle h2;
  final TextStyle h3;
  final TextStyle title;
  final TextStyle bodyL;
  final TextStyle body;
  final TextStyle label;
  final TextStyle caption;
  final TextStyle overline;
  final TextStyle mono;

  const WtType({
    required this.displayXl,
    required this.display,
    required this.h1,
    required this.h2,
    required this.h3,
    required this.title,
    required this.bodyL,
    required this.body,
    required this.label,
    required this.caption,
    required this.overline,
    required this.mono,
  });

  factory WtType.from(WatchtoPalette p) {
    final c = p.textPrimary;
    final tab = const [FontFeature.tabularFigures()];
    return WtType(
      displayXl: TextStyle(
        color: c,
        fontSize: 56,
        height: 1.05,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.5,
      ),
      display: TextStyle(
        color: c,
        fontSize: 44,
        height: 1.12,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.0,
      ),
      h1: TextStyle(
        color: c,
        fontSize: 34,
        height: 1.12,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.85,
      ),
      h2: TextStyle(
        color: c,
        fontSize: 27,
        height: 1.16,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.75,
      ),
      h3: TextStyle(
        color: c,
        fontSize: 20,
        height: 1.25,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
      ),
      title: TextStyle(
        color: c,
        fontSize: 17,
        height: 1.28,
        fontWeight: FontWeight.w600,
      ),
      bodyL: TextStyle(
        color: c,
        fontSize: 16,
        height: 1.5,
        fontWeight: FontWeight.w400,
      ),
      body: TextStyle(
        color: c,
        fontSize: 15,
        height: 1.42,
        fontWeight: FontWeight.w400,
      ),
      label: TextStyle(
        color: c,
        fontSize: 14,
        height: 1.32,
        fontWeight: FontWeight.w600,
      ),
      caption: TextStyle(
        color: p.textSecondary,
        fontSize: 13,
        height: 1.32,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.2,
      ),
      overline: TextStyle(
        color: p.textTertiary,
        fontSize: 11,
        height: 1.27,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.4,
      ),
      mono: TextStyle(
        color: c,
        fontSize: 13,
        height: 1.38,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.2,
        fontFeatures: tab,
      ),
    );
  }

  TextTheme toTextTheme() => TextTheme(
    displayLarge: displayXl,
    displayMedium: display,
    displaySmall: display,
    headlineLarge: h1,
    headlineMedium: h2,
    headlineSmall: h3,
    titleLarge: title,
    titleMedium: title,
    titleSmall: label,
    bodyLarge: bodyL,
    bodyMedium: body,
    bodySmall: caption,
    labelLarge: label,
    labelMedium: label,
    labelSmall: caption,
  );
}

extension WatchtoTypeX on BuildContext {
  static final _dark = WtType.from(WatchtoPalette.dark);
  static final _light = WtType.from(WatchtoPalette.light);
  WtType get type => palette.isDark ? _dark : _light;
  WatchtoPalette get p => palette;
}
