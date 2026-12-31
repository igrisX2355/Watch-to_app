part of 'nightscape_world.dart';

class NightscapeSoul extends StatefulWidget {
  const NightscapeSoul({
    super.key,
    required this.identity,
    required this.size,
    this.level = 0,
    this.speaking = false,
    this.excited = false,
  });

  final String identity;
  final double size, level;
  final bool speaking, excited;

  @override
  State<NightscapeSoul> createState() => _NightscapeSoulState();
}

class _NightscapeSoulState extends State<NightscapeSoul> {
  late _Spirit spirit = _Spirit(_identity(widget.identity));

  static int _identity(String identity) =>
      switch (identity.trim().toLowerCase()) {
        'nia' || 'nova' || 'orbit1' => 0,
        'remy' || 'lumi' || 'orbit0' => 1,
        'sol' || 'orbit2' => 2,
        'you' || 'mochi' || 'orbit3' => 3,
        'frost' || 'orbit4' => 4,
        'sprout' || 'orbit5' => 5,
        final name =>
          6 +
              name.codeUnits.fold<int>(
                17,
                (hash, unit) => (hash * 31 + unit) & 0x7fffffff,
              ),
      };

  @override
  void didUpdateWidget(NightscapeSoul oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.identity != oldWidget.identity) {
      spirit.dispose();
      spirit = _Spirit(_identity(widget.identity));
    }
  }

  @override
  void dispose() {
    spirit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: SizedBox.square(
      dimension: widget.size,
      child: LivingPaint(
        retainPose: true,
        painter: (clock) => _SoulPainter(
          spirit,
          clock,
          widget.speaking && widget.level.isFinite ? _unit(widget.level) : 0,
          widget.speaking,
          widget.excited,
        ),
      ),
    ),
  );
}

class _SoulPainter extends CustomPainter {
  _SoulPainter(this.spirit, this.clock, this.level, this.speaking, this.excited)
    : super(repaint: clock);
  final _Spirit spirit;
  final LivingClock? clock;
  final double level;
  final bool speaking, excited;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final side = size.shortestSide;
    canvas.save();
    canvas.translate((size.width - side) / 2, (size.height - side) / 2);
    canvas.clipRect(Rect.fromLTWH(0, 0, side, side));
    spirit.draw(
      canvas,
      side,
      clock?.seconds ?? 0,
      clock?.tier ?? LivingTier.reduced,
      clock?.light ?? Offset.zero,
      level,
      speaking,
      excited,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SoulPainter old) =>
      old.clock != clock ||
      old.spirit != spirit ||
      old.level != level ||
      old.excited != excited ||
      old.speaking != speaking;
}

class SoulCompanion {
  _Spirit? _spirit;

  void react(String identity) {
    final seed = _NightscapeSoulState._identity(identity);
    if (_spirit?.seed != seed) {
      _spirit?.dispose();
      _spirit = _Spirit(seed);
    }
    _spirit!._wasExcited = false;
  }

  void dispose() {
    _spirit?.dispose();
    _spirit = null;
  }

  void draw(Canvas canvas, LivingClock clock, Offset center, double phase) {
    final side = 23 * math.sqrt(_unit(math.sin(math.pi * phase)));
    if (side < 1 || _spirit == null) return;
    canvas.save();
    canvas.translate(center.dx - side * .5, center.dy - side * .5);
    _spirit!.draw(
      canvas,
      side,
      clock.seconds,
      clock.tier,
      clock.light,
      0,
      false,
      true,
    );
    canvas.restore();
  }
}

class _Spirit {
  _Spirit(this.seed) {
    final base = palette[seed % palette.length];
    tint = seed < 6
        ? base
        : Color.lerp(
            base,
            palette[(seed ~/ 7 + 2) % palette.length],
            (seed % 83) * .006,
          )!;
    aura.shader = ui.Gradient.radial(
      Offset.zero,
      59,
      [
        tint,
        tint.withValues(alpha: .64),
        tint.withValues(alpha: .16),
        tint.withValues(alpha: 0),
      ],
      const [0, .39, .72, 1],
    );
  }

  Path _buildBody() {
    final body = Path();
    final lobes = 3 + seed % 3;
    final points = List.generate(48, (index) {
      final angle = _tau * index / 48;
      final radius =
          32.5 *
          (1 +
              .096 * math.cos(angle * lobes + seed % 43) +
              .028 * math.sin(angle * 2 + seed % 17));
      return Offset(
        math.cos(angle) * radius,
        math.sin(angle) * radius * (seed.isEven ? .93 : 1.029),
      );
    });
    final start = (points.last + points.first) * .5;
    body.moveTo(start.dx, start.dy);
    for (var index = 0; index < points.length; index++) {
      final control = points[index];
      final end = (control + points[(index + 1) % points.length]) * .5;
      body.quadraticBezierTo(control.dx, control.dy, end.dx, end.dy);
    }
    body.close();
    jelly.shader = ui.Gradient.radial(
      const Offset(-12, -18),
      58,
      [
        Color.lerp(tint, const Color(0xfff6ffff), .39)!,
        tint,
        Color.lerp(tint, const Color(0xff15122e), .45)!,
        Color.lerp(tint, const Color(0xff090c24), .79)!,
        Color.lerp(tint, const Color(0xff302359), .18)!,
      ],
      const [0, .24, .53, .79, 1],
    );
    rim.shader = ui.Gradient.linear(
      const Offset(-20, -34),
      const Offset(24, 32),
      [
        const Color(0xf0ffffff),
        tint.withValues(alpha: .42),
        tint.withValues(alpha: .1),
        tint.withValues(alpha: .94),
      ],
      const [0, .34, .66, 1],
    );
    return body;
  }

  static const palette = [
    Color(0xffba9eff),
    Color(0xff6de8eb),
    Color(0xffffc570),
    Color(0xfff59bcb),
    Color(0xff8abaff),
    Color(0xff74f7c1),
    Color(0xffff937c),
    Color(0xffe1a2ff),
  ];
  final int seed;
  late final Color tint;
  late final body = _buildBody();
  final aura = Paint(), brush = Paint();
  late final jelly = Paint();
  late final rim = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.35;
  final pen = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  bool _wasExcited = false;
  double _burst = 0;
  static final _shells = TexturePool<int>();
  static const _shellBounds = Rect.fromLTWH(-40, -40, 80, 80);
  static const _source = Rect.fromLTWH(0, 0, 160, 160);
  static final _filter = Paint()..filterQuality = FilterQuality.low;
  ui.Image? _shell;

  ui.Image _bake() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(2)
      ..translate(40, 40);
    _paintShell(canvas);
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(160, 160);
    } finally {
      picture.dispose();
    }
  }

  void dispose() {
    if (_shell == null) return;
    _shell = null;
    _shells.release(seed);
  }

  void _paintShell(Canvas canvas) {
    canvas.drawPath(body, jelly);
    canvas.drawPath(body, rim);
    canvas.drawArc(
      const Rect.fromLTWH(-20, -23, 29, 18),
      3.66,
      1.31,
      false,
      pen
        ..color = const Color(0xbaffffff)
        ..strokeWidth = 2,
    );
  }

  void draw(
    Canvas canvas,
    double side,
    double seconds,
    LivingTier tier,
    Offset look,
    double level,
    bool speaking,
    bool excited,
  ) {
    final moving = tier != LivingTier.reduced;
    final phase = seconds * (1.87 + seed % 9 * .06) + seed % 67 * 1.49;
    final breath = moving ? math.sin(phase) : 0.0;
    final energy = speaking ? .28 + .72 * level : level;
    final voice = energy * (moving ? .74 + .26 * math.sin(seconds * 14) : 1);
    final floating = moving
        ? math.sin(phase * .73) * (excited ? 5.8 : 3.5)
        : 0.0;
    final detailed = side >= 28 && tier != LivingTier.performance;
    if (excited && !_wasExcited) _burst = seconds;
    _wasExcited = excited;
    canvas.save();
    canvas.scale(side / 120);
    canvas.translate(60, 60);
    canvas.drawCircle(Offset.zero, 59, aura);
    if (energy > 0) {
      for (var wave = 0; wave < (detailed ? 2 : 1); wave++) {
        final progress = moving ? (seconds * 1.32 + wave * .5) % 1 : wave * .5;
        canvas.drawCircle(
          Offset.zero,
          39 + voice * 5 + progress * 13,
          pen
            ..strokeWidth = 1.4 + voice * 1.85
            ..color = tint.withValues(
              alpha: (.52 + .46 * voice) * (1 - progress),
            ),
        );
      }
    }
    if (detailed && moving) {
      for (var index = 0; index < 2 + tier.index; index++) {
        final progress = (seconds * .48 + index * .383) % 1;
        final angle = phase * .46 + index * 2.4;
        final position =
            Offset.fromDirection(angle, 31 + progress * 15) +
            Offset(0, 9 * progress);
        canvas.drawCircle(
          position,
          (2.3 + energy) * (1 - progress),
          brush..color = tint.withValues(alpha: .7 * (1 - progress)),
        );
      }
    }
    if (excited) {
      final burst = moving ? _unit((seconds - _burst) / .67) : 1.0;
      final count = detailed ? 9 : 5;
      for (var index = 0; index < count; index++) {
        final angle = index * _tau / count + (moving ? phase * .21 : 0);
        final center = Offset.fromDirection(angle, 30 + burst * 18);
        final extent = 3 + (1 - burst) * 4 + 1.5 * math.cos(index * 3 + phase);
        pen
          ..color = const Color(0xfffef4b2)
          ..strokeWidth = 2.2;
        canvas.drawLine(
          center - Offset(0, extent),
          center + Offset(0, extent),
          pen,
        );
        canvas.drawLine(
          center - Offset(extent * .7, 0),
          center + Offset(extent * .7, 0),
          pen,
        );
      }
    }
    canvas.translate(look.dx * 2.2, floating + look.dy * 1.7);
    canvas.rotate(.067 * breath + .064 * look.dx);
    canvas.scale(
      1 + .047 * voice - .018 * breath,
      1 + .042 * breath + .072 * voice,
    );
    if (moving && side <= 80) {
      canvas.drawImageRect(
        _shell ??= _shells.acquire(seed, _bake),
        _source,
        _shellBounds,
        _filter,
      );
    } else {
      _paintShell(canvas);
    }
    if (detailed) {
      canvas.drawCircle(
        const Offset(5, -22),
        1.35,
        brush..color = const Color(0xcdffffff),
      );
      canvas.drawArc(
        const Rect.fromLTWH(-14, -11, 39, 36),
        .54,
        .79,
        false,
        pen
          ..color = tint.withValues(alpha: .72)
          ..strokeWidth = 1.1,
      );
    }
    canvas.translate(look.dx * 3, look.dy * 2 + 1);
    final blink = (seconds + .83 * (seed % 37)) % (3.72 + .25 * (seed % 5));
    final open = moving ? _unit((blink - 2.31).abs() / .096) : 1.0;
    const ink = Color(0xff0d1026);
    for (final sign in const [-1, 1]) {
      final eye = Offset(sign * (10.3 + seed % 3), -.6);
      if (detailed || excited) {
        canvas.drawOval(
          Rect.fromCenter(center: Offset(sign * 17, 7), width: 8, height: 4),
          brush..color = Color(excited ? 0xaaff8cba : 0x64ff9bb4),
        );
      }
      if (excited || open < .23) {
        canvas.drawArc(
          Rect.fromCenter(
            center: eye + const Offset(0, 3),
            width: 10,
            height: 11,
          ),
          3.44,
          2.56,
          false,
          pen
            ..color = ink
            ..strokeWidth = 3.4,
        );
      } else {
        canvas.drawOval(
          Rect.fromCenter(
            center: eye,
            width: 7.7,
            height: (13.2 + voice * 1.5) * open,
          ),
          brush..color = ink,
        );
        canvas.drawCircle(
          eye + Offset(-.76, -2.76 * open),
          1.54 * open,
          brush..color = const Color(0xfff4feff),
        );
      }
    }
    if (energy > .01 || excited) {
      final mouth = Rect.fromCenter(
        center: const Offset(0, 10),
        width: excited ? 12 : 7 + voice * 2,
        height: excited ? 9 : 3 + voice * 10,
      );
      canvas.drawOval(mouth, brush..color = ink);
      if (excited || voice > .45) {
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(0, 10 + mouth.height * .24),
            width: mouth.width * .6,
            height: mouth.height * .33,
          ),
          brush..color = const Color(0xfff293ab),
        );
      }
    } else if (detailed) {
      canvas.drawArc(
        const Rect.fromLTWH(-4, 4, 8, 6),
        .37,
        2.4,
        false,
        pen
          ..color = ink
          ..strokeWidth = 1.92,
      );
    }
    canvas.restore();
  }
}
