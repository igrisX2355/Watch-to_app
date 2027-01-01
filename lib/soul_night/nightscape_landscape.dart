part of 'nightscape_world.dart';

class _Landscape {
  static final waves = _seeds(350, 1264);
  static final ridges = List.generate(3, _ridge);
  static const _stripWidth = 1536;
  static const _stripHeight = 192;
  static final _strips = List.generate(
    ridges.length,
    (index) => Rect.fromLTWH(
      0,
      index * _stripHeight + 1.0,
      _stripWidth.toDouble(),
      _stripHeight - 2.0,
    ),
  );
  final _filter = Paint()..filterQuality = FilterQuality.low;
  final _glowSource = Float32List.fromList([1, 1, 127, 127]);
  final _glowTransform = Float32List.fromList([1, 0, -63, -63]);
  final _glowTint = Int32List(1);

  void _light(
    Canvas canvas,
    Offset center,
    double radius,
    Color color, {
    required double aspect,
  }) {
    if (radius <= 0 || color.a == 0) return;
    _glowTint[0] = color.toARGB32();
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(radius / 63, radius * aspect / 63);
    canvas.drawRawAtlas(
      _SkyTextures.atlas,
      _glowTransform,
      _glowSource,
      _glowTint,
      BlendMode.modulate,
      null,
      _filter,
    );
    canvas.restore();
  }

  static ui.Image bakeRidges() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint();
    for (final (layer, strip) in _strips.indexed) {
      canvas.save();
      canvas.clipRect(strip);
      canvas.translate(strip.left, strip.top);
      canvas.scale(strip.width / 1.12, strip.height / .16);
      canvas.translate(.06, -.36);
      canvas.drawPath(
        ridges[layer],
        paint
          ..color = const [
            Color(0xff191a35),
            Color(0xff10162b),
            Color(0xff090e1d),
          ][layer],
      );
      canvas.restore();
    }
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(_stripWidth, _stripHeight * ridges.length);
    } finally {
      picture.dispose();
    }
  }

  final rocks = [
    _Crag(.13, .071, .117, 1.15, 6),
    _Crag(.949, .104, .149, 1.08, 12),
    _Crag(.018, .153, .205, .92, 25),
    _Crag(.874, .097, .23, .95, 3),
    _Crag(.087, .041, .078, .85, 4),
    _Crag(1.01, .095, .094, .83, 30),
  ];
  final facets = _Triangles(450);
  final lake = Paint()
    ..shader = ui.Gradient.linear(
      Offset.zero,
      const Offset(0, 1),
      const [
        Color(0xff171b34),
        Color(0xff080f20),
        Color(0xff040910),
        Color(0xff020509),
      ],
      const [0, .11, .51, 1],
    );
  final bank = Path()
    ..moveTo(-.1, .80)
    ..lineTo(.035, .834)
    ..lineTo(.073, .837)
    ..lineTo(.124, .856)
    ..lineTo(.189, .912)
    ..lineTo(.221, .914)
    ..lineTo(.42, 1.05)
    ..lineTo(-.1, 1.05)
    ..close()
    ..moveTo(1.1, .86)
    ..lineTo(.986, .912)
    ..lineTo(.917, .903)
    ..lineTo(.876, .918)
    ..lineTo(.732, 1.05)
    ..lineTo(1.1, 1.05)
    ..close();

  static Path _ridge(int layer) {
    final random = math.Random(74 + layer * 3);
    final path = Path()..moveTo(-.06, .515);
    var previous = .42;
    for (var peak = -1; peak <= 24; peak++) {
      final elevation = .437 + .026 * layer - random.nextDouble() * .049;
      final start = (peak - 1) / 23;
      for (var tooth = 0; tooth < 10; tooth++) {
        final fraction = tooth / 10;
        path.lineTo(
          start + fraction / 23,
          previous +
              (elevation - previous) * fraction +
              random.nextDouble() * .004,
        );
      }
      previous = elevation;
    }
    return path
      ..lineTo(1.06, .515)
      ..close();
  }

  void draw(Canvas canvas, _Scene scene) {
    final width = scene.width, height = scene.height, paint = scene.paint;
    final waterline = height * .508 + scene.camera.dy * .55;
    final fire = scene.tier == LivingTier.reduced ? null : scene.fireball;
    final heat = fire?.strength ?? 0.0;
    final mountains = _SkyTextures.mountains;
    final region = Rect.fromLTWH(
      -width * .06,
      height * .36,
      width * 1.12,
      height * .16,
    );
    for (var layer = 0; layer < ridges.length; layer++) {
      final depth = .28 + .12 * layer;
      canvas.drawImageRect(
        mountains,
        _strips[layer],
        region.shift(scene.camera * depth),
        _filter,
      );
      _light(
        canvas,
        Offset(width * .61, height * (.453 + .021 * layer)),
        width * .73,
        const Color(0x254d5a93),
        aspect: .05 * height / width,
      );
    }
    if (fire != null) {
      _light(
        canvas,
        Offset(fire.head.dx, height * .421),
        scene.unit * .53,
        Color(_tint(0xff582f, .27 * heat)),
        aspect: .31,
      );
    }
    canvas.save();
    canvas.translate(0, waterline);
    canvas.scale(width, height - waterline);
    canvas.drawRect(const Rect.fromLTWH(0, 0, 1, 1), lake);
    canvas.restore();
    final moonlight = .5 + .5 * math.sin(scene.time * .58);
    _light(
      canvas,
      Offset(width * .65, height * .682),
      width * .48,
      const Color(0xc10d2d3f),
      aspect: .78 * height / width,
    );
    _light(
      canvas,
      Offset(scene.moon.dx, height * .609),
      width * .13,
      Color(_tint(0x829cdf, .16 + .05 * moonlight)),
      aspect: 1.5 * height / width,
    );
    if (fire != null) {
      _light(
        canvas,
        Offset(fire.head.dx, waterline + height * .087),
        width * .18,
        Color(_tint(0xff4516, .42 * heat)),
        aspect: 1.2 * height / width,
      );
    }
    for (final rock in rocks) {
      rock.project(scene, facets, waterline, heat);
    }
    facets.draw(canvas);
    for (var index = 0; index < 3; index++) {
      final phase = scene.time * .12 + index * 3.5;
      _light(
        canvas,
        Offset(
          width * (.22 + index * .29 + .13 * math.sin(phase)),
          waterline + height * (.008 * math.cos(phase) - .012),
        ),
        width * .68,
        Color(_tint(0x696eb2, .115 - index * .013)),
        aspect: (.046 + index * .017) * height / width,
      );
    }
    _ripples(canvas, scene, waterline, moonlight, fire);
    canvas.save();
    canvas.translate(scene.camera.dx * 1.67, scene.camera.dy * 1.67);
    canvas.scale(width, height);
    canvas.drawPath(bank, paint..color = const Color(0xff010409));
    canvas.restore();
  }

  void _ripples(
    Canvas canvas,
    _Scene scene,
    double waterline,
    double moonlight,
    _Arrival? fire,
  ) {
    final width = scene.width, height = scene.height;
    final sprites = scene.sprites;
    for (var index = 0; index < scene.detail.waves; index++) {
      final wave = waves[index];
      final depth = wave.depth * wave.depth;
      final phase = scene.time * (.62 + wave.speed) + wave.phase;
      final shift = math.sin(phase);
      final down = waterline + height * (.004 + depth * (.441 + shift * .004));
      final towardMoon = index % 4 == 0;
      final center = towardMoon
          ? scene.moon.dx
          : width * (.31 + wave.down * .53);
      final across =
          center +
          width *
              ((wave.across - .5) * (towardMoon ? .024 + .21 * depth : .45) +
                  shift * (.005 + .008 * depth)) +
          scene.camera.dx * depth;
      final length = width * (.016 + .096 * depth) * (.36 + .68 * wave.speed);
      final intensity = (1 - depth * .87) * (.63 + .37 * math.sin(phase * 2));
      sprites.add(
        across,
        down,
        length,
        towardMoon
            ? _tint(0xb5c5ff, intensity * (.36 + .21 * moonlight))
            : _tint(0x618bbd, intensity * .26),
        tile: 3,
      );
      if (fire != null && index.isEven) {
        sprites.add(
          fire.head.dx +
              width *
                  ((wave.across - .5) * (.042 + depth * .23) + shift * .008),
          down,
          length * 1.5,
          _tint(0xff7634, intensity * fire.strength * .78),
          tile: 3,
        );
      }
    }
    sprites.flush(canvas);
    if (scene.pressure > .015 && scene.touch.dy > waterline) {
      for (var index = 0; index < 3; index++) {
        final phase = (scene.time * .51 + index / 3) % 1;
        final radius = scene.unit * phase * .22;
        canvas.drawOval(
          Rect.fromCenter(
            center: scene.touch,
            width: radius * 2,
            height: radius * .28,
          ),
          scene.pen
            ..strokeWidth = 1
            ..color = Color(
              _tint(0x70d7ff, scene.pressure * (1 - phase) * .55),
            ),
        );
      }
    }
  }
}

class _Crag {
  _Crag(this.across, this.span, this.rise, this.depth, int seed) {
    final random = math.Random(seed);
    for (var index = 0; index < sides; index++) {
      final angle = index * _tau / sides + random.nextDouble() * .25;
      final radius = .73 + random.nextDouble() * .28;
      final east = radius * math.cos(angle), near = radius * math.sin(angle);
      final lean = -.27 + .1 * random.nextDouble();
      final peak = 1 - .072 * east - random.nextDouble() * .075;
      vertices.addAll([
        (east, 0, near),
        (east * .48 + lean, peak - .11 - .13 * random.nextDouble(), near * .55),
        (east * .39 + lean, peak, near * .42),
      ]);
    }
  }
  static const sides = 9;
  final double across, span, rise, depth;
  final vertices = <(double, double, double)>[];
  final screen = Float32List(sides * 6);

  final _shades = <(double, Color, int)>[];
  double? _direction;

  void _lightFaces(double direction) {
    if (_direction == direction) return;
    _direction = direction;
    _shades.clear();
    for (var side = 0; side < sides; side++) {
      final lit = math.max(0.0, vertices[side * 3].$1 * direction);
      final glint = .055 + .28 * lit * lit + .042 * math.cos(side * 17);
      for (final shine in [
        glint,
        glint * .64,
        glint + .04,
        glint * 1.35,
        .52 + glint,
      ]) {
        final shade = Color.lerp(
          const Color(0xff040812),
          const Color(0xff344677),
          shine,
        )!;
        _shades.add((.04 + shine * .67, shade, shade.toARGB32()));
      }
    }
  }

  void project(_Scene scene, _Triangles mesh, double waterline, double heat) {
    final height = scene.height, width = scene.width;
    final center = width * across + scene.camera.dx / depth;
    final baseline = waterline + height * (.006 / depth);
    for (var index = 0; index < vertices.length; index++) {
      final vertex = vertices[index];
      final perspective = 1 / (1 - vertex.$3 * .067 / depth);
      screen[2 * index] =
          center +
          (vertex.$1 * width * span * .5 + scene.camera.dx * vertex.$3 * .2) *
              perspective;
      screen[2 * index + 1] =
          baseline -
          (height * rise * vertex.$2 -
                  (baseline - height * .48) * vertex.$3 * .13) *
              perspective;
    }
    final light = scene.moon.dx / width - across;
    final warmth =
        heat * (1 - (across - (scene.fireball?.head.dx ?? 0) / width).abs());
    _lightFaces(light.sign);
    void face(int first, int second, int third, int slot) {
      final start = first * 2, end = second * 2, top = third * 2;
      final area =
          (screen[end] - screen[start]) *
              (screen[top + 1] - screen[start + 1]) -
          (screen[end + 1] - screen[start + 1]) * (screen[top] - screen[start]);
      if (area <= 0) return;
      final shade = _shades[slot];
      final highlight = warmth == 0
          ? shade.$3
          : Color.lerp(
              shade.$2,
              const Color(0xffe85033),
              warmth * shade.$1,
            )!.toARGB32();
      mesh.point(screen[start], screen[start + 1], shade.$3);
      mesh.point(screen[end], screen[end + 1], highlight);
      mesh.point(screen[top], screen[top + 1], highlight);
      if (first % 3 == 0) {
        final tint = _tint(0x01040b, .64);
        mesh.point(screen[start], screen[start + 1], tint);
        mesh.point(
          screen[end],
          baseline + (baseline - screen[end + 1]) * .68,
          second % 3 == 0 ? tint : 0x0001040b,
        );
        mesh.point(
          screen[top],
          baseline + (baseline - screen[top + 1]) * .68,
          0x0001040b,
        );
      }
    }

    for (var side = 0; side < sides; side++) {
      final base = side * 3, next = (side + 1) % sides * 3;
      final slot = side * 5;
      face(base, next, next + 1, slot);
      face(base, next + 1, base + 1, slot + 1);
      face(base + 1, next + 1, next + 2, slot + 2);
      face(base + 1, next + 2, base + 2, slot + 3);
      face(base + 2, next + 2, 2, slot + 4);
    }
  }
}
