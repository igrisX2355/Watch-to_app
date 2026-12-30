import 'package:flutter/material.dart';

import '../soul_night/appearance.dart';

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
  Color get ink => isDark ? const Color(0xff0d0e1c) : const Color(0xfff7f6ff);
  Color get frost => isDark ? const Color(0xff19192d) : const Color(0xffefedff);
  Color get smoked => ink.withValues(alpha: .88);
  Color get obsidian => bgRaised.withValues(alpha: .97);
  Color get electric => isDark ? const Color(0xff8656f4) : accentBase;

  Border get reflection => Border(
    top: BorderSide(color: borderStrong),
    left: BorderSide(color: borderStrong, width: .8),
    right: BorderSide(color: borderStrong, width: .6),
    bottom: BorderSide(color: borderStrong, width: .4),
  );

  LinearGradient sheen(Color foundation) => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color.alphaBlend(const Color(0x0effffff), foundation),
      foundation,
      Color.alphaBlend(electric.withValues(alpha: .035), foundation),
    ],
  );

  LinearGradient get panel => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: const [0, .48, 1],
    colors: isDark
        ? [const Color(0xf52a2345), obsidian, ink.withValues(alpha: .98)]
        : [bgRaised, bgBase, bgCanvas],
  );
  BoxDecoration socialPanel(BorderRadius radius) => BoxDecoration(
    borderRadius: radius,
    border: reflection,
    gradient: isDark
        ? const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xd6322355),
              Color(0xe00d0e1c),
              Color(0xe0080914),
              Color(0xd938202b),
            ],
            stops: [0, .31, .74, 1],
          )
        : panel,
  );
  static const night = WatchtoPalette(
    isDark: true,
    bgCanvas: Color(0xff070b19),
    bgBase: Color(0xff0b1024),
    bgRaised: Color(0xff111630),
    bgOverlay: Color(0xff1e2848),
    bgPlayer: Colors.black,
    glassThin: Color(0x0de1eaff),
    glassRegular: Color(0x19cbddff),
    glassThick: Color(0x2cb3cfff),
    borderHairline: Color(0x24c7deff),
    borderStrong: Color(0x42d0eaff),
    borderFocus: Color(0xff70e5f5),
    textPrimary: Color(0xffe9edff),
    textSecondary: Color(0xffc5cde5),
    textTertiary: Color(0xffa5b1d0),
    textDisabled: Color(0xff8791ae),
    textOnAccent: Colors.white,
    accentBase: Color(0xffa99bff),
    accentStrong: Color(0xffc6beff),
    accentSoft: Color(0x32a99bff),
    accentGradientStart: Color(0xff6848d6),
    accentGradientEnd: Color(0xff3f54bd),
    signalSync: Color(0xff68efd5),
    signalWarning: Color(0xffffd58a),
    signalDanger: Color(0xffff8e9d),
    signalInfo: Color(0xff70e5f5),
    scrim: Color(0xb3070b19),
    shadow: Color(0xff020513),
  );

  static const dark = WatchtoPalette(
    isDark: true,
    bgCanvas: Color(0xFF05050B),
    bgBase: Color(0xFF080914),
    bgRaised: Color(0xFF141425),
    bgOverlay: Color(0xFF22213A),
    bgPlayer: Colors.black,
    glassThin: Color(0x0FFFFFFF),
    glassRegular: Color(0x18F1EEFF),
    glassThick: Color(0x27E5E1FF),
    borderHairline: Color(0x20E8E4FF),
    borderStrong: Color(0x36E8E4FF),
    borderFocus: Color(0xFFAF92FF),
    textPrimary: Color(0xFFF8F7FF),
    textSecondary: Color(0xFFD3D1EA),
    textTertiary: Color(0xFFA6A4C2),
    textDisabled: Color(0xFF88869E),
    textOnAccent: Color(0xFFFFFFFF),
    accentBase: Color(0xFFA985FF),
    accentStrong: Color(0xFFCDAAFF),
    accentSoft: Color(0x308A54FF),
    accentGradientStart: Color(0xFF6940DA),
    accentGradientEnd: Color(0xFF5241C9),
    signalSync: Color(0xFF51E6C2),
    signalWarning: Color(0xFFFFB977),
    signalDanger: Color(0xFFFF849D),
    signalInfo: Color(0xFF83D9F9),
    scrim: Color(0xA3070614),
    shadow: Color(0xFF030310),
  );

  static const prism = WatchtoPalette(
    isDark: false,
    bgCanvas: Color(0xffecedfb),
    bgBase: Color(0xfff7faff),
    bgRaised: Color(0xffe9edf8),
    bgOverlay: Color(0xffedf1fb),
    bgPlayer: Colors.black,
    glassThin: Color(0x44ffffff),
    glassRegular: Color(0x66f7faff),
    glassThick: Color(0xaaf7faff),
    borderHairline: Color(0x3321395e),
    borderStrong: Color(0x8821395e),
    borderFocus: Color(0xff182947),
    textPrimary: Color(0xff182947),
    textSecondary: Color(0xff405174),
    textTertiary: Color(0xff4e607e),
    textDisabled: Color(0xff66738d),
    textOnAccent: Color(0xfff7faff),
    accentBase: Color(0xff21395e),
    accentStrong: Color(0xff182947),
    accentSoft: Color(0x44c9eaf5),
    accentGradientStart: Color(0xff21395e),
    accentGradientEnd: Color(0xff405174),
    signalSync: Color(0xff006751),
    signalWarning: Color(0xff815000),
    signalDanger: Color(0xffad2044),
    signalInfo: Color(0xff245287),
    scrim: Color(0x82182947),
    shadow: Color(0xff21395e),
  );

  static const light = WatchtoPalette(
    isDark: false,
    bgCanvas: Color(0xFFF6F5FF),
    bgBase: Color(0xFFFAF9FF),
    bgRaised: Color(0xFFFFFFFF),
    bgOverlay: Color(0xFFFFFFFF),
    bgPlayer: Colors.black,
    glassThin: Color(0x08291770),
    glassRegular: Color(0x10291770),
    glassThick: Color(0x1E291770),
    borderHairline: Color(0x21291770),
    borderStrong: Color(0x35291770),
    borderFocus: Color(0xFF6643DD),
    textPrimary: Color(0xFF18172E),
    textSecondary: Color(0xFF43415E),
    textTertiary: Color(0xFF5E5977),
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
  static const double focus = 2;
  static const double composer = 52;
  static double conversationInset(double width) => width < 360 ? 12 : 16;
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
  static const double quote = 14;
  static const double send = 18;
  static const double desktopPanel = 24;
  static const double composer = 26;
  static const double xl = 28;
  static const double xxl = 32;
  static const double pill = 999;
}

class Breakpoints {
  static const double compact = 600;
  static const double medium = 1024;
  static const double expanded = 1440;
}

class WtMotion {
  static const Duration press = Duration(milliseconds: 80);
  static const Duration hover = Duration(milliseconds: 120);
  static const Duration feedback = Duration(milliseconds: 160);
  static const Duration arrival = Duration(milliseconds: 180);
  static const Duration panel = Duration(milliseconds: 240);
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
  WatchtoPalette get palette => soulNight
      ? WatchtoPalette.night
      : appearance?.prism == true
      ? WatchtoPalette.prism
      : Theme.of(this).brightness == Brightness.dark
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
  bool get reduceMotion => soulNight
      ? soulStill
      : appearance?.living == true
      ? prismStill
      : MediaQuery.disableAnimationsOf(this);
}
