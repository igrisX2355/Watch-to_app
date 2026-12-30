part of 'nightscape_world.dart';

class _Seed {
  _Seed(math.Random random)
    : across = random.nextDouble(),
      down = random.nextDouble(),
      phase = random.nextDouble() * _tau,
      depth = random.nextDouble(),
      speed = random.nextDouble();
  final double across, down, phase, depth, speed;
}

List<_Seed> _seeds(int count, int seed) {
  final random = math.Random(seed);
  return List.generate(count, (_) => _Seed(random), growable: false);
}

class _Atmosphere {
  static final stars = _seeds(495, 26092);
  static final dust = _seeds(128, 1462);
  static int? captureSeed;
  final meteors = _seeds(48, captureSeed ?? math.Random().nextInt(1 << 30));
  final veil = _Triangles(512);
  final cloudPaint = Paint()..filterQuality = FilterQuality.low;
  final companion = [_Spirit(0), _Spirit(1), _Spirit(2)];

  static ui.Image _nebula() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final brush = Paint();
    final random = math.Random(462);
    canvas.drawColor(const Color(0xff020308), BlendMode.src);
    _glow(
      canvas,
      brush,
      const Offset(642, 285),
      652,
      const Color(0xd72a2350),
      aspect: .24,
    );
    _glow(
      canvas,
      brush,
      const Offset(724, 142),
      370,
      const Color(0x65231b50),
      aspect: .57,
    );
    for (var index = 0; index < 490; index++) {
      final phase = random.nextDouble();
      final spread = random.nextDouble() + random.nextDouble() - 1;
      final center = Offset(
        95 + phase * 790,
        241 -
            147 * math.sin(phase * 2.15) +
            spread * 59 +
            15 * math.sin(phase * 9) +
            5 * math.cos(phase * 29),
      );
      final radius = 4 + random.nextDouble() * (index < 140 ? 95 : 43);
      final shade = index % 5 == 0
          ? 0x070829
          : (spread > .1 ? 0x4269a1 : 0x8650ba);
      _glow(
        canvas,
        brush,
        center,
        radius,
        Color(_tint(shade, (.012 + .035 * phase) * (1 - spread.abs()))),
        aspect: .67,
      );
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(896, 320);
    picture.dispose();
    return image;
  }

  void draw(Canvas canvas, _Scene scene) {
    final width = scene.width, height = scene.height, time = scene.time;
    canvas.drawImageRect(
      _SkyTextures.nebula,
      const Rect.fromLTWH(0, 0, 896, 320),
      Rect.fromLTWH(
        -width * .04 +
            scene.camera.dx * .19 +
            math.sin(time * .047) * width * .025,
        -height * .01,
        width * 1.08,
        height * .55,
      ),
      cloudPaint,
    );
    _aurora(canvas, scene);
    final count = (scene.detail.stars * (width > height ? 1.5 : 1)).round();
    for (var index = 0; index < count; index++) {
      final star = stars[index];
      final depth = star.depth * star.depth;
      final horizontal = star.across * width + scene.camera.dx * depth * .55;
      final vertical =
          star.down * height * .445 + scene.camera.dy * depth * .45;
      final pulse = math.sin(time * (.5 + star.speed * 2.1) + star.phase);
      final tint = index % 11 == 0
          ? 0xffdaba
          : index.isEven
          ? 0xb9dfff
          : 0xd2c3ff;
      final alpha = .26 + .53 * depth + pulse * (.13 + .12 * depth);
      final radius = (.42 + depth * .82) * (scene.unit / 560).clamp(.84, 1.8);
      scene.sprites.add(
        horizontal,
        vertical,
        radius * 4.4,
        _tint(tint, alpha),
        tile: 1,
      );
      if (depth > .92) {
        scene.sprites.add(
          horizontal,
          vertical,
          radius * (6.5 + 2 * pulse),
          _tint(tint, alpha * .51),
          tile: 4,
        );
      }
    }
    scene.sprites.flush(canvas);
    _moon(canvas, scene);
    if (scene.tier != LivingTier.reduced) _shootingStars(canvas, scene);
  }

  void _aurora(Canvas canvas, _Scene scene) {
    final segments = scene.detail.veil;
    final phase = scene.time * .17;
    double lastX = 0, lastY = 0, lastHeight = 0;
    var lastColor = 0;
    for (var index = 0; index <= segments; index++) {
      final fraction = index / segments;
      final horizontal = scene.width * fraction;
      final vertical =
          scene.height *
              (.36 -
                  .126 * math.sin(fraction * 4.8 - 1.65) +
                  .02 * math.sin(phase + fraction * 14) +
                  .007 * math.cos(fraction * 30 - phase)) +
          scene.camera.dy * .42;
      final fold = math.sin(
        phase * 2 + 52 * fraction + 3 * math.sin(fraction * 17 + phase),
      );
      final extent = scene.height * (.109 + .024 * fold);
      final intensity =
          (.047 + .016 * fold + .016 * math.sin(phase + fraction * 25)) *
          _smooth((fraction - .1) * 2);
      final tint = Color.lerp(
        const Color(0xff956cff),
        const Color(0xff42d6d3),
        .42 + .4 * math.cos(fraction * 10 + phase),
      )!.toARGB32();
      final color = _tint(tint, intensity);
      if (index > 0) {
        for (final slope in const [-1.0, .23]) {
          veil.point(lastX, lastY, lastColor);
          veil.point(horizontal, vertical, color);
          veil.point(horizontal, vertical + extent * slope, tint & 0xffffff);
          veil.point(lastX, lastY, lastColor);
          veil.point(lastX, lastY + lastHeight * slope, lastColor & 0xffffff);
          veil.point(horizontal, vertical + extent * slope, tint & 0xffffff);
        }
      }
      lastX = horizontal;
      lastY = vertical;
      lastColor = color;
      lastHeight = extent;
    }
    veil.draw(canvas);
  }

  void _moon(Canvas canvas, _Scene scene) {
    final center = scene.moon, paint = scene.paint;
    final radius = scene.unit * .038;
    final pulse = .5 + .5 * math.sin(scene.time * .58);
    scene.sprites.add(center.dx, center.dy, radius * (7.3 + pulse), 0x508c93ff);
    scene.sprites.add(center.dx, center.dy, radius * 2.9, 0x628eabff);
    scene.sprites.flush(canvas);
    canvas.drawCircle(
      center,
      radius,
      paint
        ..shader = ui.Gradient.radial(
          center + Offset(radius * .43, -radius * .28),
          radius * 1.65,
          const [Color(0xff515c99), Color(0xffb6c7ef), Color(0xfff3ffff)],
          const [0, .5, 1],
        ),
    );
    final shadow = center + Offset(radius * .31, -radius * .17);
    canvas.drawCircle(
      shadow,
      radius * .928,
      paint
        ..shader = ui.Gradient.radial(
          shadow,
          radius,
          const [Color(0xff0a0d20), Color(0xff141933), Color(0xff273058)],
          const [0, .83, 1],
        ),
    );
    paint.shader = null;
    scene.sprites.add(
      center.dx - radius * .66,
      center.dy + radius * .67,
      radius * .97,
      _tint(0xe5faff, .35 + .28 * pulse),
      tile: 3,
    );
    if (scene.tier != LivingTier.reduced) {
      final conjunction = (scene.time + 18) % 83;
      if (conjunction < 9) {
        final position =
            center +
            Offset(
              (conjunction - 4.5) * radius * .68,
              radius * (.95 - .17 * conjunction),
            );
        final alpha = math.sin(math.pi * conjunction / 9);
        scene.sprites.add(
          position.dx,
          position.dy,
          radius * .9,
          _tint(0x79d8ff, alpha),
        );
        scene.sprites.flush(canvas);
        canvas.drawCircle(
          position,
          radius * .205,
          paint..color = Color(_tint(0x060919, alpha)),
        );
      }
    }
    scene.sprites.flush(canvas);
  }

  void _shootingStars(Canvas canvas, _Scene scene) {
    final slot = (scene.time / 3.1).floor();
    for (var event = slot - 1; event <= slot; event++) {
      if (event < 0) continue;
      final seed = meteors[event % meteors.length];
      final shower = event % 7 == 4;
      final count = shower ? 2 + scene.tier.index : 1;
      for (var index = 0; index < count; index++) {
        final star = meteors[(event + index) % meteors.length];
        final age =
            scene.time -
            event * 3.1 -
            (event == 0 ? -.32 : seed.depth * 1.5) -
            index * .26;
        final phase = age / (.87 + star.speed * .8);
        if (phase <= 0 || phase >= 1) continue;
        final slope = seed.phase < .96 ? 1 : -1;
        final travel = Offset(
          scene.width * (.15 + .22 * star.depth) * slope,
          scene.height * (.066 + seed.speed * .123),
        );
        final start = Offset(
          scene.width * (.28 + .61 * star.across),
          scene.height * (.018 + .153 * star.down),
        );
        final head = start + travel * phase;
        final tail = head - travel * math.min(.68, phase);
        final strength = math.sin(phase * math.pi) * (.44 + .54 * star.depth);
        final rgb = index == 3 ? 0xffbc94 : 0xb7daff;
        final pen = scene.pen
          ..strokeWidth =
              (.64 + .9 * star.depth) * (scene.unit / 600).clamp(.74, 1.6);
        pen.shader = ui.Gradient.linear(
          tail,
          head,
          [
            Color(_tint(rgb, 0)),
            Color(_tint(rgb, strength * .24)),
            Color(_tint(rgb, strength)),
          ],
          const [0, .67, 1],
        );
        canvas.drawLine(tail, head, pen..color = const Color(0xffffffff));
        pen.shader = null;
        scene.sprites.add(head.dx, head.dy, 9, _tint(rgb, strength), tile: 1);
        scene.sprites.add(head.dx, head.dy, 18, _tint(rgb, strength * .35));
      }
    }
    scene.sprites.flush(canvas);
  }

  static const _anchors = [
    (.18, .43),
    (.62, .39),
    (.78, .54),
    (.33, .61),
    (.10, .76),
    (.89, .82),
    (.45, .25),
    (.52, .85),
    (.05, .57),
    (.73, .91),
    (.24, .68),
    (.95, .38),
    (.49, .48),
    (.11, .18),
    (.64, .64),
  ];

  void companions(Canvas canvas, _Scene scene) {
    final time = scene.time, unit = scene.unit;
    for (var index = 0; index < scene.tier.dust; index++) {
      final mote = dust[index];
      final depth = mote.depth + .28;
      final horizontal =
          mote.across * scene.width +
          scene.camera.dx * depth +
          unit * .023 * math.sin(mote.phase + time * .24);
      final vertical = ((mote.down - time * .008 * depth) % 1) * scene.height;
      scene.sprites.add(
        horizontal,
        vertical,
        depth * 5,
        _tint(
          index.isEven ? 0xe5b1ff : 0x8ddcff,
          .2 + .18 * math.sin(mote.phase + time * .87),
        ),
        tile: 1,
      );
    }
    if (scene.pressure > .01) {
      scene.sprites.add(
        scene.touch.dx,
        scene.touch.dy,
        unit * .33,
        _tint(0x8f83ff, scene.pressure * .21),
      );
    }
    scene.sprites.flush(canvas);
    Offset? previous;
    for (var index = 0; index < scene.detail.souls; index++) {
      final anchor = _anchors[index], seed = dust[index];
      final phase = seed.phase + time * (.5 + seed.speed * .38);
      final radius = unit * (.004 + seed.depth * .005);
      var center =
          Offset(
            scene.width * anchor.$1 + .021 * unit * math.sin(phase * .64),
            scene.height * anchor.$2 + .014 * unit * math.cos(phase),
          ) +
          scene.camera * (.7 + seed.depth);
      final color = _Spirit.palette[index % _Spirit.palette.length];
      final toward = scene.touch - center;
      final attraction =
          scene.pressure * _unit(1 - toward.distance / (unit * .56));
      if (attraction > .02) {
        center += toward * (.45 * attraction);
        final pen = scene.pen
          ..strokeWidth = .75
          ..color = color.withValues(alpha: .42 * attraction);
        canvas.drawLine(center, scene.touch, pen);
        if (previous != null && (previous - center).distance < unit * .3) {
          canvas.drawLine(center, previous, pen);
        }
        previous = center;
      }
      final rgb = color.toARGB32();
      for (var trail = 6; trail >= 1; trail--) {
        final fraction = trail / 6;
        scene.sprites.add(
          center.dx + math.sin(phase + fraction * 3) * fraction * radius,
          center.dy + radius * fraction * 3.8,
          radius * (1.2 - fraction * .7),
          _tint(rgb, .68 - .57 * fraction),
        );
      }
      scene.sprites.add(
        center.dx,
        center.dy,
        radius * (5 + attraction * 4),
        _tint(rgb, .53 + .28 * math.sin(phase)),
      );
      scene.sprites.add(
        center.dx,
        center.dy,
        radius * 3,
        _tint(rgb, .98),
        tile: 1,
      );
      scene.sprites.add(
        center.dx,
        center.dy,
        radius * 1.42,
        0xedf3ffff,
        tile: 1,
      );
    }
    scene.sprites.flush(canvas);
    final count = scene.tier == LivingTier.performance ? 1 : 3;
    for (var index = 0; index < count; index++) {
      final anchor = const [(.93, .24), (.046, .81), (.94, .79)][index];
      final center =
          Offset(
            scene.width * anchor.$1 +
                unit * .013 * math.sin(time * .44 + index),
            scene.height * anchor.$2 +
                unit * .018 * math.sin(time * .61 + index * 3),
          ) +
          scene.camera;
      final side = math.min(unit * .061, 44.0);
      canvas.save();
      canvas.translate(center.dx - side / 2, center.dy - side / 2);
      companion[index].draw(
        canvas,
        side,
        time,
        scene.tier,
        (scene.touch - center) / scene.width,
        0,
        false,
        scene.pressure > .35 && (scene.touch - center).distance < unit * .2,
      );
      canvas.restore();
    }
  }
}
