import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../soul_night/appearance.dart';
import '../soul_night/living_motion.dart';
import '../soul_night/prism_widgets.dart';

enum GlassTier { thin, regular, liquid, smoked, thick, cinema }

/// Layered translucent surface: fill + backdrop blur + top-lit hairline border
/// + soft shadow. Falls back to a solid raised surface when motion is reduced.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.tier = GlassTier.regular,
    this.radius,
    this.padding,
    this.fill,
    this.gradient,
    this.border,
    this.shadow,
    this.blur,
    this.onTap,
  });

  final Widget child;
  final GlassTier tier;
  final BorderRadius? radius;
  final EdgeInsetsGeometry? padding;
  final Color? fill;
  final Gradient? gradient;
  final Border? border;
  final List<BoxShadow>? shadow;
  final double? blur;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (context.appearance?.living == true && tier != GlassTier.cinema) {
      final pane = PrismPane(
        backed: tier == GlassTier.thick || tier == GlassTier.smoked,
        padding: padding ?? EdgeInsets.zero,
        child: child,
      );
      final surface = onTap == null
          ? pane
          : LivingControl(
              card: true,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(onTap: onTap, child: pane),
              ),
            );
      return tier == GlassTier.thick ? LivingOverlay(child: surface) : surface;
    }
    final p = context.palette;
    final reduce = context.reduceMotion;
    final r = radius ?? BorderRadius.circular(Radii.lg);
    final sigma = reduce || tier == GlassTier.cinema ? 0.0 : blur ?? 0.0;
    final baseFill =
        fill ??
        switch (tier) {
          GlassTier.thin => p.glassThin,
          GlassTier.regular => p.glassRegular,
          GlassTier.liquid => p.glassThick,
          GlassTier.smoked => p.smoked,
          GlassTier.thick => p.obsidian,
          GlassTier.cinema => const Color(0xe0090914),
        };
    final effectiveFill = reduce && tier != GlassTier.cinema
        ? Color.alphaBlend(baseFill, p.bgRaised)
        : baseFill;

    Widget content = Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: gradient ?? p.sheen(effectiveFill),
        borderRadius: r,
        border: border ?? p.reflection,
      ),
      child: child,
    );

    if (sigma > 0) {
      content = ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: content,
        ),
      );
    }

    if (shadow != null) {
      content = DecoratedBox(
        decoration: BoxDecoration(borderRadius: r, boxShadow: shadow),
        child: content,
      );
    }

    if (onTap != null) {
      content = MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(onTap: onTap, child: content),
      );
    }
    return content;
  }
}
