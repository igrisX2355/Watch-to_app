import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'appearance.dart';
import 'sky.dart';

enum Soul {
  lumi('Lumi', 0xff57eaff, 0xff2570cb),
  nova('Nova', 0xffd4a5ff, 0xff7642ea),
  sol('Sol', 0xffffde71, 0xffef6337),
  mochi('Mochi', 0xffffb6d8, 0xffed5293),
  frost('Frost', 0xffc3faff, 0xff5086fe),
  sprout('Sprout', 0xff89ffd5, 0xff149e89),
  momo('Momo', 0xffb3ffff, 0xff8063ff),
  pip('Pip', 0xfffffced, 0xfffa88c4);

  const Soul(this.name, this.light, this.deep);
  final String name;
  final int light, deep;
  static const avatars = [lumi, nova, sol, mochi, frost, sprout];
  static Soul fromSeed(String seed, String fallback) {
    final slot = seed.startsWith('orbit')
        ? int.tryParse(seed.substring(5))
        : null;
    final identity = seed.isEmpty ? fallback : seed;
    return avatars[(slot ??
            identity.codeUnits.fold<int>(
              0,
              (hash, unit) => (hash * 31 + unit) & 0x7fffffff,
            )) %
        avatars.length];
  }
}

enum Mood { calm, sleepy, surprised, laughing, love, wave, curious, lost }

class SoulAvatar extends StatelessWidget {
  const SoulAvatar(
    this.soul, {
    super.key,
    required this.size,
    this.animate = true,
    this.mood = Mood.calm,
    this.speaking = false,
  });
  final Soul soul;
  final double size;
  final bool animate, speaking;
  final Mood mood;
  @override
  Widget build(BuildContext context) {
    final settings = context.appearance;
    final tick =
        animate &&
        context.animateSouls &&
        TickerMode.valuesOf(context).enabled &&
        (soul == Soul.momo || settings?.enabled(SoulFeature.avatars) == true);
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: SoulPainter(
          soul,
          mood,
          settings?.enabled(SoulFeature.winter) ?? false,
          clock: tick ? SoulClock.of(context) : null,
          speaking: speaking,
        ),
      ),
    );
  }
}

class SoulPainter extends CustomPainter {
  SoulPainter(
    this.soul,
    this.mood,
    this.winter, {
    this.clock,
    this.speaking = false,
    this.pose = 0,
    this.fiery = false,
  }) : super(repaint: clock);
  final Soul soul;
  final Mood mood;
  final bool winter, speaking, fiery;
  final double pose;
  final ValueListenable<double>? clock;

  static final bodies = {for (final soul in Soul.values) soul: _body(soul)};
  static Path _body(Soul soul) {
    final body = Path();
    switch (soul) {
      case Soul.lumi:
        body.moveTo(14, 61);
        body.cubicTo(11, 1, 89, 1, 86, 61);
        for (var left = 86; left > 14; left -= 18) {
          body.cubicTo(left.toDouble(), 91, left - 18.0, 85, left - 18.0, 61);
        }
      case Soul.nova:
        final corners = List.generate(
          10,
          (index) =>
              const Offset(50, 51) +
              Offset.fromDirection(
                -math.pi / 2 + index * math.pi / 5,
                index.isEven ? 53 : 29,
              ),
        );
        for (var index = 0; index < 10; index++) {
          final corner = corners[index];
          final start = Offset.lerp(corner, corners[(index + 9) % 10], .34)!;
          final end = Offset.lerp(corner, corners[(index + 1) % 10], .34)!;
          if (index == 0) {
            body.moveTo(start.dx, start.dy);
          } else {
            body.lineTo(start.dx, start.dy);
          }
          body.quadraticBezierTo(corner.dx, corner.dy, end.dx, end.dy);
        }
      case Soul.sol:
        body.moveTo(47, 90);
        body.cubicTo(19, 90, 7, 61, 27, 32);
        body.quadraticBezierTo(29, 51, 40, 28);
        body.quadraticBezierTo(48, 14, 40, 5);
        body.quadraticBezierTo(68, 14, 65, 40);
        body.quadraticBezierTo(79, 29, 76, 21);
        body.cubicTo(99, 64, 81, 90, 47, 90);
      case Soul.mochi:
        body.moveTo(26, 79);
        body.cubicTo(-2, 78, 1, 43, 22, 40);
        body.cubicTo(26, 8, 73, 8, 78, 40);
        body.cubicTo(104, 44, 99, 81, 75, 79);
        body.quadraticBezierTo(50, 96, 26, 79);
      case Soul.frost:
        body.addPolygon(const [
          Offset(50, 6),
          Offset(80, 30),
          Offset(88, 63),
          Offset(67, 86),
          Offset(33, 86),
          Offset(12, 63),
          Offset(20, 30),
        ], true);
      case Soul.sprout:
        body.addOval(const Rect.fromLTRB(15, 23, 85, 90));
      case Soul.momo:
        body.moveTo(14, 52);
        body.cubicTo(14, 0, 85, 2, 85, 51);
        body.cubicTo(85, 73, 73, 78, 86, 86);
        body.cubicTo(67, 95, 64, 78, 50, 85);
        body.cubicTo(29, 96, 14, 76, 14, 52);
      case Soul.pip:
        body.addOval(const Rect.fromLTRB(16, 15, 84, 83));
    }
    return body..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final time = clock?.value ?? 0;
    final phase = time * 1.4 + soul.index * 2.7;
    final beat = clock == null ? pose : math.sin(phase);
    final bright = fiery ? const Color(0xffffdf55) : Color(soul.light);
    final deep = fiery ? const Color(0xffff591c) : Color(soul.deep);
    final ink = const Color(0xff171532);
    final paint = Paint();
    void oval(
      double left,
      double top,
      double width,
      double height,
      Color tint,
    ) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(left, top),
          width: width,
          height: height,
        ),
        paint..color = tint,
      );
    }

    void line(Path path, Color tint, double width) => canvas.drawPath(
      path,
      Paint()
        ..color = tint
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round,
    );
    canvas.save();
    canvas.scale(size.width / 100);
    canvas.translate(0, beat * (speaking ? 4 : 2));
    glow(canvas, const Offset(50, 51), 64, bright, speaking ? .85 : .52);
    if (soul == Soul.sprout) {
      canvas.drawPath(
        Path()
          ..moveTo(50, 30)
          ..quadraticBezierTo(19, 32, 25, 7)
          ..quadraticBezierTo(51, 4, 50, 30)
          ..quadraticBezierTo(48, 3, 77, 4)
          ..quadraticBezierTo(82, 30, 50, 30),
        paint..color = bright,
      );
    }
    if (soul == Soul.pip) {
      oval(35 + beat * 6, 82, 16, 14, bright);
      oval(65 + beat * 6, 82, 16, 14, bright);
    }
    final path = bodies[soul]!;
    canvas.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.22, -.29),
          radius: .62,
          colors: [Colors.white, bright, deep],
          stops: const [0, .52, 1],
        ).createShader(const Rect.fromLTWH(0, 0, 100, 100)),
    );
    line(path, Colors.white70, 1.8);
    if (soul == Soul.frost) {
      line(
        Path()
          ..moveTo(20, 30)
          ..lineTo(50, 37)
          ..lineTo(80, 30)
          ..moveTo(50, 37)
          ..lineTo(50, 6),
        Colors.white54,
        2.5,
      );
    }
    if (soul == Soul.momo || soul == Soul.pip || soul == Soul.lumi) {
      oval(14, 59 + beat * 6, 16, 22, bright);
      oval(86, (mood == Mood.wave ? 32 : 59) - beat * 9, 16, 22, bright);
    }
    if (size.width >= 40) oval(37, 31, 13, 6, Colors.white60);
    final sleep =
        mood == Mood.sleepy ||
        (clock != null && (time + soul.index * .32) % 4.7 < .13);
    final eyeHeight = soul == Soul.pip || soul == Soul.momo ? 18.0 : 14.0;
    final eyeLine = soul == Soul.sol ? 54.0 : 49.0;
    for (final side in [-1, 1]) {
      final center = 50 + side * 13.0 + (mood == Mood.curious ? 4 : 0);
      oval(50 + side * 21.0, eyeLine + 10, 11, 6, const Color(0xaaff709f));
      if (sleep || mood == Mood.laughing) {
        line(
          Path()
            ..moveTo(center - 5, eyeLine)
            ..quadraticBezierTo(
              center,
              eyeLine + (sleep ? 7 : -9),
              center + 5,
              eyeLine,
            ),
          ink,
          3.4,
        );
      } else if (mood == Mood.love) {
        canvas.drawPath(
          Path()
            ..moveTo(center, 56)
            ..cubicTo(center - 22, 42, center - 5, 36, center, 45)
            ..cubicTo(center + 5, 36, center + 22, 42, center, 56),
          paint..color = const Color(0xffe53975),
        );
      } else {
        oval(center, eyeLine, eyeHeight * .64, eyeHeight, ink);
        oval(center - 1.6, eyeLine - 3, 3.5, 4, Colors.white);
      }
    }
    if (speaking ||
        mood == Mood.surprised ||
        mood == Mood.laughing ||
        mood == Mood.lost) {
      oval(
        50,
        eyeLine + 11,
        9,
        speaking ? 8 + 4 * math.sin(time * 17) : 10,
        ink,
      );
    } else {
      line(
        Path()
          ..moveTo(46, eyeLine + 9)
          ..quadraticBezierTo(50, eyeLine + 14, 54, eyeLine + 9),
        ink,
        2.7,
      );
    }
    if (winter && size.width >= 32) {
      if (soul == Soul.pip || soul == Soul.mochi || soul == Soul.frost) {
        canvas.drawPath(
          Path()
            ..moveTo(26, 24)
            ..quadraticBezierTo(50, -10, 85, 15)
            ..quadraticBezierTo(74, 11, 72, 24),
          paint..color = const Color(0xffec3e64),
        );
        oval(49, 24, 50, 9, Colors.white);
        oval(85, 15, 12, 12, Colors.white);
      } else {
        line(
          Path()
            ..moveTo(23, 71)
            ..quadraticBezierTo(50, 84, 78, 71)
            ..moveTo(64, 77)
            ..lineTo(69, 89),
          const Color(0xffce2951),
          8,
        );
        line(
          Path()
            ..moveTo(29, 72)
            ..quadraticBezierTo(51, 82, 75, 72),
          const Color(0xffffcc90),
          2,
        );
      }
    }
    if (soul == Soul.pip && !winter || soul == Soul.momo || soul == Soul.nova) {
      canvas.drawPath(
        Path()
          ..moveTo(78, 1)
          ..lineTo(81, 10)
          ..lineTo(89, 13)
          ..lineTo(81, 16)
          ..lineTo(78, 24)
          ..lineTo(75, 16)
          ..lineTo(67, 13)
          ..lineTo(75, 10)
          ..close(),
        paint..color = const Color(0xffffdb84),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(SoulPainter old) =>
      old.soul != soul ||
      old.mood != mood ||
      old.winter != winter ||
      old.clock != clock ||
      old.speaking != speaking ||
      old.pose != pose ||
      old.fiery != fiery;
}

class Momo extends StatefulWidget {
  const Momo({
    super.key,
    this.size = 48,
    this.mood = Mood.calm,
    this.draggable = false,
    this.people = 0,
    this.sentId,
  });
  final int people;
  final String? sentId;
  final double size;
  final Mood mood;
  final bool draggable;
  @override
  State<Momo> createState() => _MomoState();
}

class _MomoState extends State<Momo> {
  int _taps = 0;
  Mood? _response;
  @override
  void didUpdateWidget(Momo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.people > oldWidget.people) {
      _response = Mood.wave;
      _taps++;
    } else if (widget.sentId != null && widget.sentId != oldWidget.sentId) {
      _response = Mood.curious;
      _taps++;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (context.appearance?.enabled(SoulFeature.companion) == false) {
      return const SizedBox.shrink();
    }
    if (!context.animateSouls) {
      return SoulAvatar(Soul.momo, size: widget.size, animate: false);
    }
    return Semantics(
      button: true,
      label: 'Play with Momo',
      child: GestureDetector(
        onTap: () => setState(() {
          _taps++;
          _response = _taps.isEven ? Mood.laughing : Mood.love;
        }),
        onHorizontalDragEnd: widget.draggable
            ? (details) => context.appearance!.update(
                dockRight: (details.primaryVelocity ?? 0) > 0,
              )
            : null,
        child: TweenAnimationBuilder<double>(
          key: ValueKey(_taps),
          duration: const Duration(milliseconds: 770),
          tween: Tween(begin: _response == null ? 1.0 : 0.0, end: 1.0),
          onEnd: () {
            _response = null;
          },
          builder: (context, progress, _) => Transform.rotate(
            angle: math.sin(progress * math.pi * 4) * .24,
            child: SoulAvatar(
              Soul.momo,
              size: widget.size,
              mood: progress < 1 ? _response ?? widget.mood : widget.mood,
            ),
          ),
        ),
      ),
    );
  }
}
