import 'package:flutter/material.dart';

/// Watchto design tokens — single source of truth (mirrors docs/design-system.md).
class WatchtoPalette {
  final bool isDark;
  final Color bgCanvas;
  final Color bgBase;
  final Color bgRaised;
  final Color bgOverlay;
  final Color bgPlayer;
  final Color glassThin;
  final Color glassRegular;
  final Color glassThick;
  final Color borderHairline;
  final Color borderStrong;
  final Color borderFocus;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color textDisabled;
  final Color textOnAccent;
  final Color accentBase;
  final Color accentStrong;
  final Color accentSoft;
  final Color accentGradientStart;
  final Color accentGradientEnd;
  final Color signalSync;
  final Color signalWarning;
  final Color signalDanger;
  final Color signalInfo;
  final Color scrim;
  final Color shadow;

  const WatchtoPalette({
    required this.isDark,
    required this.bgCanvas,
    required this.bgBase,
    required this.bgRaised,
    required this.bgOverlay,
    required this.bgPlayer,
    required this.glassThin,
    required this.glassRegular,
    required this.glassThick,
    required this.borderHairline,
    required this.borderStrong,
    required this.borderFocus,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.textDisabled,
    required this.textOnAccent,
    required this.accentBase,
    required this.accentStrong,
    required this.accentSoft,
    required this.accentGradientStart,
    required this.accentGradientEnd,
    required this.signalSync,
    required this.signalWarning,
    required this.signalDanger,
    required this.signalInfo,
    required this.scrim,
    required this.shadow,
  });

  LinearGradient get action => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accentGradientStart, accentGradientEnd],
  );
  LinearGradient get panel => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: const [0, .48, 1],
    colors: isDark
        ? const [Color(0xff231e40), Color(0xff100f21), Color(0xff131224)]
        : [bgRaised, bgBase, bgCanvas],
  );
  BoxDecoration socialPanel(BorderRadius radius) => BoxDecoration(
    borderRadius: radius,
    border: Border.all(color: borderStrong),
    gradient: isDark
        ? const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xff2d2048),
              Color(0xff141124),
              Color(0xff0b0a16),
              Color(0xff281823),
            ],
            stops: [0, .25, .73, 1],
          )
        : panel,
  );
  static const dark = WatchtoPalette(
    isDark: true,
    bgCanvas: Color(0xFF070711),
    bgBase: Color(0xFF0B0B17),
    bgRaised: Color(0xFF141425),
    bgOverlay: Color(0xFF1A192F),
    bgPlayer: Color(0xFF040409),
    glassThin: Color(0x0AFFFFFF),
    glassRegular: Color(0x10FFFFFF),
    glassThick: Color(0x1FFFFFFF),
    borderHairline: Color(0x1FFFFFFF),
    borderStrong: Color(0x38FFFFFF),
    borderFocus: Color(0xFFAF92FF),
    textPrimary: Color(0xFFF8F7FF),
    textSecondary: Color(0xFFD3D1EA),
    textTertiary: Color(0xFFA6A4C2),
    textDisabled: Color(0xFF88869E),
    textOnAccent: Color(0xFFFFFFFF),
    accentBase: Color(0xFFAC83FF),
    accentStrong: Color(0xFFCDAAFF),
    accentSoft: Color(0x308A54FF),
    accentGradientStart: Color(0xFF862BE9),
    accentGradientEnd: Color(0xFF524EE4),
    signalSync: Color(0xFF51E6C2),
    signalWarning: Color(0xFFFFC170),
    signalDanger: Color(0xFFFF849D),
    signalInfo: Color(0xFF70DDFB),
    scrim: Color(0xA3070614),
    shadow: Color(0xFF030310),
  );

  static const light = WatchtoPalette(
    isDark: false,
    bgCanvas: Color(0xFFF6F5FF),
    bgBase: Color(0xFFFAF9FF),
    bgRaised: Color(0xFFFFFFFF),
    bgOverlay: Color(0xFFFFFFFF),
    bgPlayer: Color(0xFF040409),
    glassThin: Color(0x08291770),
    glassRegular: Color(0x10291770),
    glassThick: Color(0x1E291770),
    borderHairline: Color(0x21291770),
    borderStrong: Color(0x35291770),
    borderFocus: Color(0xFF6643DD),
    textPrimary: Color(0xFF18172E),
    textSecondary: Color(0xFF43415E),
    textTertiary: Color(0xFF65617C),
    textDisabled: Color(0xFF817E99),
    textOnAccent: Color(0xFFFFFFFF),
    accentBase: Color(0xFF6030D4),
    accentStrong: Color(0xFF512AAE),
    accentSoft: Color(0x18683BE1),
    accentGradientStart: Color(0xFF7822DF),
    accentGradientEnd: Color(0xFF4946D7),
    signalSync: Color(0xFF00735D),
    signalWarning: Color(0xFF935000),
    signalDanger: Color(0xFFBA2149),
    signalInfo: Color(0xFF135FB5),
    scrim: Color(0x82121129),
    shadow: Color(0xFF201749),
  );
}

class WtSize {
  static const double glyph = 22;
  static const double smallGlyph = 18;
  static const double target = 48;
  static const double keyline = 1;
  static const double focus = 1.6;
  static const double column = 480;
  static const double sheet = 560;
}

class Spacing {
  static const double s1 = 2;
  static const double s2 = 4;
  static const double s3 = 8;
  static const double s4 = 12;
  static const double s5 = 16;
  static const double s6 = 20;
  static const double s7 = 24;
  static const double s8 = 32;
  static const double s9 = 40;
  static const double s10 = 48;
  static const double s11 = 64;
  static const double s12 = 80;
  static const double s13 = 96;
}

class Radii {
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 26;
  static const double xxl = 32;
  static const double pill = 999;
}

class Breakpoints {
  static const double compact = 600;
  static const double medium = 1024;
  static const double expanded = 1440;
}

class WtMotion {
  static const Duration instant = Duration(milliseconds: 90);
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration base = Duration(milliseconds: 200);
  static const Duration gentle = Duration(milliseconds: 280);
  static const Duration cinematic = Duration(milliseconds: 420);
  static const Duration slow = Duration(milliseconds: 600);

  static const Curve standard = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve emphasized = Cubic(0.05, 0.7, 0.1, 1.0);
}

class WtElevation {
  static List<BoxShadow> e1(bool dark) => [
    BoxShadow(
      color: Colors.black.withValues(alpha: dark ? 0.30 : 0.10),
      blurRadius: 2,
      offset: const Offset(0, 1),
    ),
  ];

  static List<BoxShadow> e2(bool dark) => [
    BoxShadow(
      color: Colors.black.withValues(alpha: dark ? 0.35 : 0.12),
      blurRadius: 24,
      offset: const Offset(0, 8),
      spreadRadius: -8,
    ),
  ];

  static List<BoxShadow> e3(bool dark) => [
    BoxShadow(
      color: Colors.black.withValues(alpha: dark ? 0.45 : 0.16),
      blurRadius: 48,
      offset: const Offset(0, 20),
      spreadRadius: -12,
    ),
  ];
}

extension WatchtoPaletteX on BuildContext {
  WatchtoPalette get palette => Theme.of(this).brightness == Brightness.dark
      ? WatchtoPalette.dark
      : WatchtoPalette.light;
  bool get isCompact => MediaQuery.sizeOf(this).width < Breakpoints.compact;
  bool get isMedium => MediaQuery.sizeOf(this).width < Breakpoints.medium;
  bool get isExpanded => MediaQuery.sizeOf(this).width < Breakpoints.expanded;
  EdgeInsets get pageInsets {
    final gutter = isCompact ? Spacing.s5 : Spacing.s8;
    return EdgeInsets.fromLTRB(
      gutter,
      isCompact ? Spacing.s6 : Spacing.s8,
      gutter,
      Spacing.s8,
    );
  }

  Duration motion([Duration duration = WtMotion.base]) =>
      reduceMotion ? Duration.zero : duration;
  AnimationStyle get sheetMotion => reduceMotion
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: WtMotion.gentle,
          reverseDuration: WtMotion.base,
        );
  bool get reduceMotion => MediaQuery.disableAnimationsOf(this);
}
