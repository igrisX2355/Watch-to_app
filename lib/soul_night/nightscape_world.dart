import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'appearance.dart';
import 'frame_profile.dart';
import 'living_stage.dart';
import 'texture_pool.dart';

part 'nightscape_atmosphere.dart';
part 'nightscape_landscape.dart';
part 'nightscape_arrival.dart';
part 'nightscape_soul.dart';

const _tau = math.pi * 2;
double _unit(double value) => value.clamp(0.0, 1.0);
double _smooth(double value) {
  final amount = _unit(value);
  return amount * amount * (3 - 2 * amount);
}

int _tint(int rgb, double alpha) =>
    ((_unit(alpha) * 255).round() << 24) | (rgb & 0xffffff);

const _mist = [
  Color(0xffffffff),
  Color(0xd2ffffff),
  Color(0x74ffffff),
  Color(0x2cffffff),
  Color(0x09ffffff),
  Color(0x00ffffff),
];

void _glow(
  Canvas canvas,
  Paint paint,
  Offset center,
  double radius,
  Color color, {
  double aspect = 1,
}) {
  if (radius <= 0 || color.a == 0) return;
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.scale(radius, radius * aspect);
  paint.color = const Color(0xffffffff);
  paint.shader = ui.Gradient.radial(
    Offset.zero,
    1,
    [for (final stop in _mist) color.withValues(alpha: color.a * stop.a)],
    const [0, .2, .4, .6, .8, 1],
  );
  canvas.drawCircle(Offset.zero, 1, paint);
  paint.shader = null;
  canvas.restore();
}

class NightscapeWorld extends StatefulWidget {
  const NightscapeWorld({super.key, this.arrival = false});
  final bool arrival;

  @visibleForTesting
  static void resetCapture({int? meteorSeed}) {
    _Scene._launched = false;
    _Atmosphere.captureSeed = meteorSeed;
  }

  @override
  State<NightscapeWorld> createState() => _NightscapeWorldState();
}

class _NightscapeWorldState extends State<NightscapeWorld> {
  final _scene = _Scene();
  static bool _warmed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_warmed || !widget.arrival || LivingStage.of(context)?.running != true)
      return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_warmed || !mounted || !widget.arrival || !_scene.visible) return;
      _warmed = true;
      unawaited(
        const _NightWarmUp().execute().catchError((Object error) {
          debugPrint('Nightscape shader preflight unavailable: $error');
        }),
      );
    });
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: SizedBox.expand(
      child: LivingPaint(
        retainPose: true,
        painter: (clock) => _WorldPainter(_scene, clock, widget.arrival),
      ),
    ),
  );

  @override
  void dispose() {
    _scene.dispose();
    super.dispose();
  }
}

class _NightWarmUp extends ShaderWarmUp {
  const _NightWarmUp();

  @override
  Future<void> warmUpOnCanvas(Canvas canvas) async {
    _SkyTextures.acquire();
    try {
      final sparks = _Sprites()..bounds = size;
      for (var tile = 0; tile < 3; tile++) {
        sparks.add(
          20 + tile * 26.0,
          42,
          14,
          0xbbe6ceff,
          tile: tile,
          angle: .31,
        );
      }
      sparks.flush(canvas);
      final shard = _Triangles(1)
        ..point(6, 14, 0xffad3c24)
        ..point(41, 9, 0xfffd9e7a)
        ..point(18, 60, 0xff502361);
      shard.draw(canvas);
      _glow(canvas, Paint(), const Offset(60, 60), 24, const Color(0x6827baff));
    } finally {
      _SkyTextures.release();
    }
  }
}

class _WorldPainter extends CustomPainter {
  _WorldPainter(this.scene, this.clock, this.arrival) : super(repaint: clock);
  final _Scene scene;
  final LivingClock? clock;
  final bool arrival;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    profilePaint();
    scene.draw(canvas, size, clock, arrival);
  }

  @override
  bool shouldRepaint(_WorldPainter old) =>
      old.scene != scene || old.clock != clock || old.arrival != arrival;
}

class _Detail {
  const _Detail(
    this.stars,
    this.waves,
    this.souls,
    this.veil,
    this.fire,
    this.fragments,
    this.subdivisions,
  );
  final int stars, waves, souls, veil, fire, fragments, subdivisions;

  static const tiers = {
    LivingTier.reduced: _Detail(155, 154, 7, 56, 0, 0, 0),
    LivingTier.performance: _Detail(76, 56, 5, 24, 18, 15, 1),
    LivingTier.balanced: _Detail(140, 132, 8, 52, 38, 34, 2),
    LivingTier.rich: _Detail(220, 216, 11, 82, 58, 64, 2),
    LivingTier.ultra: _Detail(330, 350, 15, 128, 92, 106, 3),
  };
}

class _SkyTextures {
  static int _users = 0;
  static ui.Image? _atlas, _nebula, _mountains;

  static ui.Image get atlas => _atlas ??= _Sprites._atlas();
  static ui.Image get nebula => _nebula ??= _Atmosphere._nebula();
  static ui.Image get mountains => _mountains ??= _Landscape.bakeRidges();

  static void acquire() => _users++;

  static void release() {
    if (--_users > 0) return;
    _atlas?.dispose();
    _nebula?.dispose();
    _mountains?.dispose();
    _mountains = null;
    _atlas = _nebula = null;
  }
}

class _Scene {
  _Scene() {
    _SkyTextures.acquire();
  }
  static bool _launched = false;
  final sky = _Atmosphere();
  final shore = _Landscape();
  final sprites = _Sprites();
  final paint = Paint();
  final pen = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  _Arrival? fireball;
  bool visible = false;
  late Size size;
  late _Detail detail;
  late LivingTier tier;
  late double time, width, height, unit, pressure;
  late Offset camera, moon, touch;

  void draw(Canvas canvas, Size bounds, LivingClock? clock, bool arrival) {
    visible = clock?.running == true;
    size = bounds;
    width = size.width;
    height = size.height;
    unit = size.shortestSide;
    tier = clock?.tier ?? LivingTier.reduced;
    detail = _Detail.tiers[tier]!;
    time = clock?.seconds ?? 0;
    pressure = clock?.pressure ?? 0;
    final light = clock?.light ?? Offset.zero;
    if (arrival && clock != null && !_launched) {
      _launched = true;
      fireball = _Arrival(time);
    }
    if (!arrival || (clock != null && fireball?.update(this) == false)) {
      fireball = null;
    }
    final approach = clock == null ? 0.0 : fireball?.strength ?? 0;
    camera =
        Offset(
          math.sin(time * .13) * .007 - light.dx * .021 + approach * .008,
          math.sin(time * .19) * .004 - light.dy * .012 - approach * .004,
        ) *
        unit;
    if (clock != null && fireball != null) fireball!.head += camera * .46;
    touch = Offset((1 + light.dx) * width * .5, (1 + light.dy) * height * .5);
    moon = Offset(width * .73, height * .316) + camera * .23;
    sprites.bounds = size;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final zoom = .012 * pressure + .023 * approach;
    canvas.translate(-width * zoom * .5, -height * zoom * .48);
    canvas.scale(1 + zoom);
    sky.draw(canvas, this);
    if (clock != null) fireball?.draw(canvas, this);
    shore.draw(canvas, this);
    sky.companions(canvas, this);
    canvas.restore();
  }

  void dispose() {
    for (final spirit in sky.companion) {
      spirit.dispose();
    }
    _SkyTextures.release();
    fireball = null;
  }
}

class _Sprites {
  static const _capacity = 768;
  final transforms = Float32List(_capacity * 4);
  final regions = Float32List(_capacity * 4);
  final colors = Int32List(_capacity);
  final paint = Paint()..filterQuality = FilterQuality.low;
  late Size bounds;
  int count = 0;

  static ui.Image _atlas() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final brush = Paint();
    const white = Color(0xffffffff);
    const center = Offset(64, 64);
    _glow(canvas, brush, center, 63, white);
    canvas.translate(128, 0);
    _glow(canvas, brush, center, 61, const Color(0x60ffffff));
    canvas.drawCircle(
      center,
      18,
      brush
        ..color = const Color(0x96ffffff)
        ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 10),
    );
    brush.maskFilter = null;
    _glow(canvas, brush, center, 29, white);
    canvas.drawCircle(center, 10, brush..color = white);
    canvas.translate(128, 0);
    _glow(canvas, brush, center, 62, const Color(0xc0ffffff));
    final random = math.Random(1267);
    for (var index = 0; index < 90; index++) {
      final distance = random.nextDouble() * 43;
      _glow(
        canvas,
        brush,
        center + Offset.fromDirection(index * 2.4, distance),
        6 + random.nextDouble() * 18,
        const Color(0x60ffffff),
      );
    }
    canvas.translate(128, 0);
    _glow(canvas, brush, center, 63, white, aspect: .06);
    _glow(canvas, brush, center, 40, white, aspect: .13);
    canvas.translate(128, 0);
    _glow(canvas, brush, center, 63, white, aspect: .11);
    canvas.translate(64, 64);
    canvas.rotate(math.pi / 2);
    _glow(canvas, brush, Offset.zero, 60, white, aspect: .1);
    final picture = recorder.endRecording();
    final atlas = picture.toImageSync(640, 128);
    picture.dispose();
    return atlas;
  }

  void add(
    double horizontal,
    double vertical,
    double radius,
    int tint, {
    int tile = 0,
    double angle = 0,
  }) {
    if (horizontal < -radius ||
        vertical < -radius ||
        horizontal > bounds.width + radius ||
        vertical > bounds.height + radius ||
        radius <= 0 ||
        tint >>> 24 == 0) {
      return;
    }
    final slot = count * 4;
    final cosine = angle == 0 ? radius : radius * math.cos(angle);
    final sine = angle == 0 ? 0.0 : radius * math.sin(angle);
    final halfHeight = tile == 3 ? 8.0 : 64.0;
    transforms[slot] = cosine / 64;
    transforms[slot + 1] = sine / 64;
    transforms[slot + 2] = horizontal - cosine + sine * (halfHeight / 64);
    transforms[slot + 3] = vertical - cosine * (halfHeight / 64) - sine;
    regions[slot] = tile * 128.0;
    regions[slot + 1] = 64 - halfHeight;
    regions[slot + 2] = (tile + 1) * 128.0;
    regions[slot + 3] = 64 + halfHeight;
    colors[count++] = tint;
  }

  void flush(Canvas canvas) {
    if (count == 0) return;
    canvas.drawRawAtlas(
      _SkyTextures.atlas,
      Float32List.sublistView(transforms, 0, count * 4),
      Float32List.sublistView(regions, 0, count * 4),
      Int32List.sublistView(colors, 0, count),
      BlendMode.modulate,
      null,
      paint,
    );
    count = 0;
  }
}

class _Triangles {
  _Triangles(int capacity)
    : points = Float32List(capacity * 6),
      colors = Int32List(capacity * 3);

  final Float32List points;
  final Int32List colors;
  final paint = Paint();
  int count = 0;

  void point(double horizontal, double vertical, int color) {
    points[count * 2] = horizontal;
    points[count * 2 + 1] = vertical;
    colors[count++] = color;
  }

  void draw(Canvas canvas) {
    if (count == 0) return;
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      Float32List.sublistView(points, 0, count * 2),
      colors: Int32List.sublistView(colors, 0, count),
    );
    canvas.drawVertices(mesh, BlendMode.dst, paint);
    mesh.dispose();
    count = 0;
  }
}
