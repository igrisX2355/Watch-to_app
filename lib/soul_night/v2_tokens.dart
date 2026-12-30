import 'package:flutter/material.dart';

import 'appearance.dart';
import 'living_stage.dart';

extension LivingPalette on BuildContext {
  Color get glassInk => nightscape ? Midnight.ink : PrismTokens.ink;
  Color get glassMuted => nightscape ? Midnight.muted : PrismTokens.muted;
  Color get glassBase => nightscape ? Midnight.panel : PrismTokens.solidGlass;
  Color get glassAccent => nightscape ? Midnight.violet : PrismTokens.navy;
  Color get glassOnAccent => nightscape ? Midnight.black : PrismTokens.white;
}

abstract final class Midnight {
  static const black = Color(0xff050610);
  static const panel = Color(0xff141524);
  static const ink = Color(0xfffaf8ff);
  static const muted = Color(0xffc6c6df);
  static const violet = Color(0xffc3afff);
  static const frost = Color(0xff99e6f7);
  static const rim = Color(0x668696d7);
  static const scheme = ColorScheme.dark(
    primary: violet,
    onPrimary: black,
    secondary: frost,
    onSecondary: black,
    surface: panel,
    onSurface: ink,
    onSurfaceVariant: muted,
    primaryContainer: Color(0xff423660),
    onPrimaryContainer: ink,
  );
}

abstract final class PrismTokens {
  static const ink = Color(0xff182947);
  static const muted = Color(0xff405174);
  static const navy = Color(0xff21395e);
  static const lavender = Color(0xffd9ceff);
  static const ice = Color(0xffc9eaf5);
  static const peach = Color(0xffffd3bc);
  static const white = Color(0xfff7faff);
  static const solidGlass = Color(0xffe9edf8);
  static const target = 48.0;
  static const radius = 30.0;
  static const maxContentWidth = 1080.0;
  static const press = Duration(milliseconds: 120);
  static const transition = Duration(milliseconds: 240);
  static const reveal = Duration(milliseconds: 420);
}

@immutable
class PrismEffects {
  const PrismEffects({required this.motion, required this.solid, this.tier});

  factory PrismEffects.of(BuildContext context) {
    final appearance = context.appearance;
    final reduced = context.prismStill;
    return PrismEffects(
      tier: LivingStage.of(context)?.tier,
      motion: reduced
          ? SoulMotion.reduced
          : appearance?.prismMotion ?? SoulMotion.balanced,
      solid:
          MediaQuery.highContrastOf(context) ||
          appearance?.prismReadability == true,
    );
  }

  final SoulMotion motion;
  final LivingTier? tier;
  final bool solid;
  bool get still => motion == SoulMotion.reduced;
  double get blurSigma => solid || still
      ? 0
      : tier != null
      ? tier!.blur
      : motion == SoulMotion.full
      ? 12
      : 8;
  int get maxBackdropLayers => blurSigma == 0 ? 0 : 2;
  int get maxDecorativeLayers => 5;
  int get maxConcurrentControllers => still ? 0 : 1;
  double get revealDistance => still
      ? 0
      : motion == SoulMotion.full
      ? 12
      : 6;
  Duration get duration => still ? Duration.zero : PrismTokens.transition;
}

class PrismLook extends StatelessWidget {
  const PrismLook({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final midnight = context.nightscape;
    return Theme(
      data: base.copyWith(
        brightness: midnight ? Brightness.dark : Brightness.light,
        colorScheme: midnight
            ? Midnight.scheme
            : const ColorScheme.light(
                primary: PrismTokens.navy,
                onPrimary: PrismTokens.white,
                secondary: PrismTokens.muted,
                surface: PrismTokens.solidGlass,
                onSurface: PrismTokens.ink,
              ),
        textTheme: base.textTheme.apply(
          bodyColor: context.glassInk,
          displayColor: context.glassInk,
        ),
        iconTheme: IconThemeData(color: context.glassInk),
        dividerColor: context.glassMuted.withValues(alpha: .25),
        scaffoldBackgroundColor: context.glassBase,
        materialTapTargetSize: MaterialTapTargetSize.padded,
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: context.glassInk, fontSize: 16, height: 1.4),
        child: child,
      ),
    );
  }
}
