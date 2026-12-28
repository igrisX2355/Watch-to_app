import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../utils/utils.dart' show isWindowsDesktop;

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
        isWindowsDesktop ? 'Soul Watch' : 'Watchto',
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
      CustomPaint(size: Size.square(size), painter: const _Prism());
}

class _Prism extends CustomPainter {
  const _Prism();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100);
    final frame = Path()
      ..fillType = PathFillType.evenOdd
      ..moveTo(11, 18)
      ..quadraticBezierTo(11, -1, 29, 7)
      ..lineTo(88, 39)
      ..quadraticBezierTo(106, 50, 88, 61)
      ..lineTo(29, 93)
      ..quadraticBezierTo(11, 101, 11, 82)
      ..close()
      ..moveTo(34, 32)
      ..quadraticBezierTo(34, 28, 39, 30)
      ..lineTo(69, 47)
      ..quadraticBezierTo(74, 50, 69, 53)
      ..lineTo(39, 70)
      ..quadraticBezierTo(34, 72, 34, 68)
      ..close();
    const bounds = Rect.fromLTWH(0, 0, 100, 100);
    canvas.drawShadow(frame, const Color(0xff794bff), 7, true);
    canvas.drawPath(
      frame,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xffb9fcff),
            Color(0xff7568ff),
            Color(0xff8225eb),
            Color(0xffff80ed),
          ],
        ).createShader(bounds),
    );
    canvas.clipPath(frame);
    canvas.drawPath(
      Path()
        ..moveTo(8, 2)
        ..lineTo(100, 0)
        ..lineTo(100, 69)
        ..lineTo(35, 28)
        ..close(),
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0x22ffffff), Color(0xffff8ef1)],
        ).createShader(bounds),
    );
    canvas.drawPath(
      Path()
        ..moveTo(10, 93)
        ..lineTo(77, 48)
        ..lineTo(94, 65)
        ..lineTo(12, 103)
        ..close(),
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xff5624f8), Color(0x88eb7dff)],
        ).createShader(bounds),
    );
    canvas.drawPath(
      frame,
      Paint()
        ..color = Colors.white38
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_Prism old) => false;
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
