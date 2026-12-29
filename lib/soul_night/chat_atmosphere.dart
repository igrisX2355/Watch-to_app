import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'appearance.dart';
import 'sky.dart';

class SoulChatBackdrop extends StatelessWidget {
  const SoulChatBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final appearance = context.appearance!;
    final moving = context.animateSouls &&
        appearance.enabled(SoulFeature.stars);
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _ChatAtmosphere(
                    clock: moving ? SoulClock.of(context) : null,
                    stars: appearance.enabled(SoulFeature.stars),
                    lighting: appearance.enabled(SoulFeature.lighting),
                    intensity: appearance.intensity,
                    dark: context.palette.isDark,
                  ),
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _ChatAtmosphere extends CustomPainter {
  _ChatAtmosphere({required this.clock, required this.stars,
    required this.lighting, required this.intensity, required this.dark})
      : super(repaint: clock);
  final ValueListenable<double>? clock;
  final bool stars, lighting, dark;
  final double intensity;
  static final _points = List.generate(24, (index) {
    final random = math.Random(481 + index * 37);
    final edge = index.isEven ? .02 : .85;
    return Offset(edge + random.nextDouble() * .13, random.nextDouble());
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final bounds = Offset.zero & size;
    final paint = Paint();
    if (lighting) {
      for (final (center, color) in [
        (Offset(size.width, size.height * .07), const Color(0xffa78bfa)),
        (Offset(0, size.height * .88), const Color(0xff67e8f9)),
      ]) {
        final radius = size.shortestSide * .82;
        paint.shader = ui.Gradient.radial(center, radius, [
          color.withValues(alpha: (dark ? .085 : .045) * intensity),
          color.withValues(alpha: 0),
        ]);
        canvas.drawRect(bounds, paint);
      }
      paint.shader = null;
    }
    if (!stars) return;
    final time = clock?.value ?? 0;
    for (var index = 0; index < _points.length; index++) {
      final point = _points[index];
      final center = Offset(point.dx * size.width, point.dy * size.height);
      final shimmer = .55 + .45 * math.sin(time * .75 + index * 1.7);
      final radius = index % 7 == 0 ? 1.15 : .55;
      paint.color = (index.isEven ? const Color(0xffc4b5fd) : const Color(0xffa5f3fc))
          .withValues(alpha: (.12 + shimmer * .32) * intensity);
      canvas.drawCircle(center, radius, paint);
      if (index % 7 == 0) {
        paint.strokeWidth = .65;
        final reach = 2.5 + shimmer;
        canvas.drawLine(center - Offset(reach, 0), center + Offset(reach, 0), paint);
        canvas.drawLine(center - Offset(0, reach), center + Offset(0, reach), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_ChatAtmosphere oldDelegate) =>
      clock != oldDelegate.clock || stars != oldDelegate.stars ||
      lighting != oldDelegate.lighting || intensity != oldDelegate.intensity ||
      dark != oldDelegate.dark;
}
