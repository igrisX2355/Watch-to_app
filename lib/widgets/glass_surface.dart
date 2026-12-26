import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

enum GlassTier { thin, regular, thick }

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
    final p = context.palette;
    final reduce = context.reduceMotion;
    final r = radius ?? BorderRadius.circular(Radii.lg);
    final sigma = blur ?? 0;
    final baseFill =
        fill ??
        switch (tier) {
          GlassTier.thin => p.glassThin,
          GlassTier.regular => p.glassRegular,
          GlassTier.thick => p.bgRaised.withValues(alpha: .93),
        };
    final effectiveFill = reduce
        ? p.bgRaised.withValues(alpha: 0.94)
        : baseFill;
    final b = border ?? Border.all(color: p.borderHairline, width: 1);
    final sh = shadow ?? const [];

    Widget content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: gradient == null ? effectiveFill : null,
        gradient: gradient,
        borderRadius: r,
        border: b,
        boxShadow: sh,
      ),
      child: child,
    );

    if (!reduce && sigma > 0) {
      content = ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: content,
        ),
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
