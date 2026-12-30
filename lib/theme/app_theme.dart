import 'package:flutter/material.dart';

import 'tokens.dart';
import 'text_styles.dart';

class AppTheme {
  static ThemeData soulNight() => _build(WatchtoPalette.night, Brightness.dark);
  static ThemeData prismGlass() => _build(WatchtoPalette.prism, Brightness.light);
  static ThemeData light() => _build(WatchtoPalette.light, Brightness.light);
  static ThemeData dark() => _build(WatchtoPalette.dark, Brightness.dark);

  static ThemeData _build(WatchtoPalette p, Brightness brightness) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: p.accentBase,
          brightness: brightness,
        ).copyWith(
          primary: p.accentBase,
          onPrimary: p.isDark ? p.bgCanvas : p.textOnAccent,
          secondary: p.signalSync,
          onSecondary: p.isDark ? const Color(0xFF06251B) : Colors.white,
          primaryContainer: p.accentSoft,
          onPrimaryContainer: p.accentStrong,
          surfaceContainer: p.bgRaised,
          surfaceContainerHigh: p.bgOverlay,
          onSurfaceVariant: p.textSecondary,
          surface: p.bgBase,
          onSurface: p.textPrimary,
          error: p.signalDanger,
          onError: Colors.white,
          outline: p.borderStrong,
          shadow: p.shadow,
        );

    final type = WtType.from(p);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.bgBase,
      canvasColor: p.bgBase,
      textTheme: type.toTextTheme(),
      visualDensity: VisualDensity.standard,
      splashColor: p.accentSoft.withValues(alpha: 0.25),
      highlightColor: p.accentSoft.withValues(alpha: 0.12),
      iconTheme: IconThemeData(color: p.textSecondary, size: 22),
      dividerColor: p.borderHairline,
      focusColor: p.accentSoft,
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: p.accentBase,
        selectionColor: p.accentBase.withValues(alpha: .3),
        selectionHandleColor: p.accentBase,
      ),
      disabledColor: p.textDisabled,
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: p.accentBase,
        thumbColor: p.accentStrong,
        inactiveTrackColor: p.glassThick,
        overlayColor: p.accentSoft,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.accentStrong,
        linearTrackColor: p.glassThick,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.bgOverlay.withValues(alpha: .97),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.send),
          side: BorderSide(color: p.borderStrong),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.obsidian,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: p.textTertiary,
        modalBarrierColor: p.scrim,
        constraints: const BoxConstraints(maxWidth: WtSize.sheet),
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(Radii.xl),
          ),
          side: BorderSide(color: p.borderHairline),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.obsidian,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.xl),
          side: BorderSide(color: p.borderStrong),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.glassRegular,
        selectedColor: p.accentSoft,
        shape: const StadiumBorder(),
        side: BorderSide(color: p.borderHairline),
        labelStyle: type.label,
        showCheckmark: false,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: p.bgOverlay,
          borderRadius: BorderRadius.circular(Radii.xs),
          border: Border.all(color: p.borderHairline),
        ),
        textStyle: type.caption.copyWith(color: p.textPrimary),
        waitDuration: const Duration(milliseconds: 120),
      ),
    );
  }
}
