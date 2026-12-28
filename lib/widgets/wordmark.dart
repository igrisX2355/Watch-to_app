import 'package:flutter/material.dart';

import '../theme/tokens.dart';

class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 22, this.showMark = true});
  final double size;
  final bool showMark;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (showMark) ...[
        WatchMark(size: size * 1.28),
        SizedBox(width: size * .3),
      ],
      Text(
        'Soul Watch',
        style: TextStyle(
          color: context.palette.textPrimary,
          fontSize: size,
          letterSpacing: -size * .045,
          height: 1.1,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );
}

class WatchMark extends StatelessWidget {
  const WatchMark({super.key, this.size = 32});
  final double size;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const _SoulMark());
}

class _SoulMark extends CustomPainter {
  const _SoulMark();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100);
    final paint = Paint();
    const white = Color(0xffffffff);
    const ink = Color(0xff251457);
    const bounds = Rect.fromLTWH(0, 0, 100, 100);
    canvas.drawOval(
      bounds,
      paint
        ..shader = const RadialGradient(
          colors: [Color(0xff957aff), Color(0x99754aff), Color(0x006240ff)],
          stops: [0, .55, 1],
        ).createShader(bounds),
    );

    final soul = Path()
      ..moveTo(12, 72)
      ..cubicTo(32, 66, 3, 28, 39, 18)
      ..cubicTo(52, 14, 51, 9, 53, 6)
      ..cubicTo(55, 2, 65, 11, 64, 18)
      ..cubicTo(95, 28, 93, 89, 55, 92)
      ..cubicTo(34, 94, 18, 87, 11, 77)
      ..quadraticBezierTo(8, 73, 12, 72)
      ..close();
    canvas.drawPath(
      soul,
      paint
        ..shader = const RadialGradient(
          center: Alignment(-.15, -.35),
          radius: .68,
          colors: [
            white,
            Color(0xffc7ffff),
            Color(0xff76ddff),
            Color(0xff8470ff),
            Color(0xfffa9cff),
          ],
          stops: [0, .37, .57, .78, 1],
        ).createShader(bounds),
    );
    canvas.drawPath(
      soul,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xffdcffff),
    );
    paint.shader = null;

    for (final side in [-1, 1]) {
      final eye = Offset(52 + 13.0 * side, 38);
      canvas.drawOval(
        Rect.fromCenter(center: eye, width: 8, height: 13),
        paint..color = ink,
      );
      canvas.drawCircle(eye.translate(-1, -3), 1.5, paint..color = white);
      canvas.drawOval(
        Rect.fromCenter(
          center: eye.translate(6.0 * side, 8),
          width: 9,
          height: 4.5,
        ),
        paint..color = const Color(0xffff91be),
      );
    }
    canvas.drawPath(
      Path()
        ..moveTo(48, 43)
        ..quadraticBezierTo(52, 49, 56, 43),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.5
        ..color = ink,
    );

    const badge = Rect.fromLTWH(29, 51, 46, 32);
    final button = RRect.fromRectAndRadius(badge, const Radius.circular(10));
    canvas.drawRRect(
      button.shift(const Offset(0, 3)),
      paint..color = const Color(0x885829b8),
    );
    canvas.drawRRect(button.inflate(1.5), paint..color = white);
    canvas.drawRRect(
      button,
      paint
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffff673f), Color(0xffff174b), Color(0xffd60066)],
        ).createShader(badge),
    );
    paint.shader = null;
    canvas.drawPath(
      Path()
        ..moveTo(47, 57)
        ..lineTo(63, 67)
        ..lineTo(47, 77)
        ..close(),
      paint..color = white,
    );

    final star = Path()
      ..moveTo(0, -1.2)
      ..quadraticBezierTo(.12, -.12, 1, 0)
      ..quadraticBezierTo(.12, .12, 0, 1.2)
      ..quadraticBezierTo(-.12, .12, -1, 0)
      ..quadraticBezierTo(-.12, -.12, 0, -1.2);
    for (final (center, radius, color) in const [
      (Offset(17, 21), 10.0, Color(0xffffdf70)),
      (Offset(83, 15), 6.0, white),
      (Offset(88, 79), 8.0, Color(0xffffdf70)),
      (Offset(9, 52), 4.0, white),
    ]) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.scale(radius);
      canvas.drawPath(star, paint..color = color);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SoulMark old) => false;
}

class OrbitMark extends StatelessWidget {
  const OrbitMark({super.key, this.size = 84});
  final double size;
  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox(
      width: size * 3,
      height: size * 1.65,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                radius: .54,
                colors: [
                  context.palette.accentBase.withValues(alpha: .28),
                  Colors.transparent,
                ],
              ),
            ),
          ),
          for (final tilt in [-.27, .18])
            Transform.rotate(
              angle: tilt,
              child: Container(
                width: size * 2.6,
                height: size * .74,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.all(
                    Radius.elliptical(size * 1.3, size * .37),
                  ),
                  border: Border.all(
                    color: context.palette.accentBase.withValues(
                      alpha: tilt < 0 ? .58 : .24,
                    ),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: context.palette.accentSoft,
                      blurRadius: 14,
                      blurStyle: BlurStyle.outer,
                    ),
                  ],
                ),
              ),
            ),
          WatchMark(size: size),
        ],
      ),
    ),
  );
}
