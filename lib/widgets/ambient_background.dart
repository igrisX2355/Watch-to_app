import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

class AmbientBackground extends StatelessWidget {
  const AmbientBackground({
    super.key,
    this.child,
    this.intensity = 1,
    this.player = false,
  });
  final Widget? child;
  final double intensity;
  final bool player;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.palette.bgCanvas,
    child: Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _Light(context.palette.isDark, player ? .6 : intensity),
          ),
        ),
        ?child,
      ],
    ),
  );
}

class _Light extends CustomPainter {
  const _Light(this.dark, this.intensity);
  final bool dark;
  final double intensity;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final width = size.width;
    final height = size.height;
    final extent = math.min(width, height);
    void wash(Offset focus, Color hue, double radius, double strength) {
      final area = Rect.fromCircle(center: focus, radius: radius);
      canvas.drawRect(
        area,
        Paint()
          ..shader = RadialGradient(
            colors: [
              hue.withValues(alpha: strength * intensity * (dark ? 1 : .42)),
              hue.withValues(alpha: 0),
            ],
          ).createShader(area),
      );
    }

    wash(
      Offset(width * .17, -height * .06),
      const Color(0xff5442e7),
      extent * .94,
      .23,
    );
    wash(
      Offset(width, height * .14),
      const Color(0xff9e38fd),
      extent * .58,
      .14,
    );
    wash(
      Offset(width * .92, height),
      const Color(0xff2844ec),
      extent * .75,
      .13,
    );
    if (intensity <= 1) return;
    final path = Path()
      ..moveTo(-width * .03, height * .78)
      ..cubicTo(
        width * .05,
        height * .13,
        width * .83,
        height * .45,
        width * 1.04,
        height * .02,
      );
    final bounds = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..shader = LinearGradient(
        colors: [
          const Color(0xffcd5cff).withValues(alpha: .42),
          Colors.transparent,
          const Color(0xff538bff).withValues(alpha: .58),
        ],
      ).createShader(bounds);
    canvas.drawPath(path, paint..strokeWidth = 1.4);
    for (final spread in [10.0, 32.0]) {
      canvas.drawPath(
        path,
        paint
          ..strokeWidth = spread * .55
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, spread),
      );
    }
  }

  @override
  bool shouldRepaint(_Light old) =>
      dark != old.dark || intensity != old.intensity;
}
