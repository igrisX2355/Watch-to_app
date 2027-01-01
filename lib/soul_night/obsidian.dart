import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'appearance.dart';
import 'living_stage.dart';

class ObsidianOrbit extends StatefulWidget {
  const ObsidianOrbit({super.key});

  @override
  State<ObsidianOrbit> createState() => _ObsidianOrbitState();
}

class _ObsidianOrbitState extends State<ObsidianOrbit> {
  ObsidianMesh? _mesh;

  @override
  Widget build(BuildContext context) {
    final reduced = LivingStage.of(context)?.tier == LivingTier.reduced;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: LivingPaint(
          retainPose: true,
          painter: (clock) {
            final tier = reduced
                ? LivingTier.reduced
                : clock?.tier ?? _mesh?.tier ?? LivingTier.reduced;
            if (_mesh?.tier != tier) _mesh = ObsidianMesh(tier);
            return _OrbitPainter(_mesh!, clock);
          },
        ),
      ),
    );
  }
}

class ObsidianMesh {
  ObsidianMesh(this.tier) {
    final resolution = switch (tier) {
      LivingTier.performance => (64, 8),
      LivingTier.balanced => (112, 12),
      LivingTier.rich => (160, 18),
      LivingTier.ultra => (224, 26),
      LivingTier.reduced => (144, 16),
    };
    columns = resolution.$1;
    rows = resolution.$2 + 1;
    final count = (columns + 1) * rows;
    _source = Float32List(count * 6);
    positions = Float32List(count * 2);
    colors = Int32List(count);
    depth = Float32List(count);
    _next = Int32List(count);
    indices = Uint16List(columns * (rows - 1) * 6);
    for (var column = 0; column <= columns; column++) {
      final angle = 2 * math.pi * column / columns;
      final cosine = math.cos(angle), sine = math.sin(angle);
      final twist = math.cos(1.5 * angle), lift = math.sin(1.5 * angle);
      for (var row = 0; row < rows; row++) {
        final across = .32 * (row / (rows - 1) - .5);
        final base = (column * rows + row) * 6;
        _source[base] = (.46 + across * twist) * cosine;
        _source[base + 1] = (.74 + across * twist) * sine;
        _source[base + 2] = .24 * math.sin(2 * angle) + across * lift;
        final tangentX =
            -(.46 + across * twist) * sine - 1.5 * across * lift * cosine;
        final tangentY =
            (.74 + across * twist) * cosine - 1.5 * across * lift * sine;
        final tangentZ = .48 * math.cos(2 * angle) + 1.5 * across * twist;
        final normalX = tangentY * lift - tangentZ * twist * sine;
        final normalY = tangentZ * twist * cosine - tangentX * lift;
        final normalZ = twist * (tangentX * sine - tangentY * cosine);
        final length = math.sqrt(
          normalX * normalX + normalY * normalY + normalZ * normalZ,
        );
        _source[base + 3] = normalX / length;
        _source[base + 4] = normalY / length;
        _source[base + 5] = normalZ / length;
      }
    }
  }

  final LivingTier tier;
  late final int columns, rows;
  late final Float32List _source, positions, depth;
  late final Int32List colors, _next;
  late final Uint16List indices;
  final _heads = Int32List(256);

  void project(double time, Offset light, double pressure) {
    final yaw = .46 + .47 * math.sin(time * .29) + .42 * light.dx;
    final pitch = -.13 + .21 * math.sin(time * .43) + .32 * light.dy;
    final cosYaw = math.cos(yaw), sinYaw = math.sin(yaw);
    final cosPitch = math.cos(pitch), sinPitch = math.sin(pitch);
    final lampX = .34 + .54 * light.dx + .21 * math.sin(.73 * time);
    final lampY = -.56 + .62 * light.dy;
    final lampScale = 1 / math.sqrt(1 + lampX * lampX + lampY * lampY);
    final focal = 3.6 - pressure * .55;
    final sweep = math.sin(time * .93) * .65 + light.dy * .36;
    for (var index = 0; index < colors.length; index++) {
      final base = index * 6;
      final horizontal = _source[base] * cosYaw + _source[base + 2] * sinYaw;
      final distance = _source[base + 2] * cosYaw - _source[base] * sinYaw;
      final vertical = _source[base + 1] * cosPitch - distance * sinPitch;
      final view = distance * cosPitch + _source[base + 1] * sinPitch;
      depth[index] = view;
      final scale = (.445 + pressure * .022) * focal / (focal - view);
      positions[index * 2] = .5 + scale * horizontal;
      positions[index * 2 + 1] = .46 + scale * vertical;
      final normalX = _source[base + 3] * cosYaw + _source[base + 5] * sinYaw;
      final rotated = _source[base + 5] * cosYaw - _source[base + 3] * sinYaw;
      final normalY = _source[base + 4] * cosPitch - rotated * sinPitch;
      final normalZ = rotated * cosPitch + _source[base + 4] * sinPitch;
      final lamp = ((normalX * lampX + normalY * lampY + normalZ) * lampScale)
          .abs();
      final shine = lamp * lamp * lamp * lamp;
      final reflection = vertical - sweep + normalY * normalZ * .48;
      final streak = 1 / (1 + 240 * reflection * reflection);
      final fresnel = 1 - normalZ.abs();
      final row = index % rows;
      final edge = row == 0 || row == rows - 1;
      final rim = edge ? .64 : fresnel * fresnel * .32;
      final tint = (.5 + horizontal + .28 * normalX * normalZ).clamp(0.0, 1.0);
      final glow =
          36 * shine + 118 * shine * shine * shine + 78 * streak + 139 * rim;
      final value = 12 + 8 * view + 80 * rim;
      final red = (value + glow * (1.05 - tint * .55)).round().clamp(0, 255);
      final green = (value + glow * (.45 + tint * .53)).round().clamp(0, 255);
      final blue = (value + 17 + glow * 1.38).round().clamp(0, 255);
      colors[index] =
          (edge ? 0xff000000 : 0xe8000000) | red << 16 | green << 8 | blue;
    }
    _heads.fillRange(0, _heads.length, -1);
    for (var column = 0; column < columns; column++) {
      for (var row = 0; row < rows - 1; row++) {
        final index = column * rows + row;
        final middle = (depth[index] + depth[index + rows + 1]) * .5;
        final bucket = (128 + middle * 127).round().clamp(0, 255);
        _next[index] = _heads[bucket];
        _heads[bucket] = index;
      }
    }
    var cursor = 0;
    for (final head in _heads) {
      for (var index = head; index >= 0; index = _next[index]) {
        indices[cursor++] = index;
        indices[cursor++] = index + 1;
        indices[cursor++] = index + rows;
        indices[cursor++] = index + rows;
        indices[cursor++] = index + 1;
        indices[cursor++] = index + rows + 1;
      }
    }
  }
}

class _OrbitPainter extends CustomPainter {
  _OrbitPainter(this.mesh, this.clock) : super(repaint: clock);
  final ObsidianMesh mesh;
  final LivingClock? clock;
  final _paint = Paint();
  static final _shadow = Paint()
    ..shader = ui.Gradient.radial(Offset.zero, .36, const [
      Color(0x779b8cff),
      Color(0x0000ccff),
    ]);
  static final _spark = Paint()
    ..shader = ui.Gradient.radial(
      Offset.zero,
      1,
      const [Color(0xffffffff), Color(0x887bddff), Color(0x008879ff)],
      const [0, .28, 1],
    );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final time = clock?.seconds ?? 0;
    final light = clock?.light ?? Offset.zero;
    mesh.project(time, light, clock?.pressure ?? 0);
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      mesh.positions,
      colors: mesh.colors,
      indices: mesh.indices,
    );
    final unit = size.shortestSide;
    canvas.save();
    canvas.translate((size.width - unit) / 2, (size.height - unit) / 2);
    canvas.scale(unit);
    canvas.translate(.045 * light.dx, .026 * light.dy + .014 * math.sin(time));
    canvas.save();
    canvas.translate(.5, .89);
    canvas.scale(1, .18);
    canvas.drawCircle(Offset.zero, .36, _shadow);
    canvas.restore();
    canvas.drawVertices(vertices, BlendMode.dst, _paint);
    vertices.dispose();
    for (var orbit = 0; orbit < 3; orbit++) {
      final turns = time * .065 + orbit / 3 + .08;
      final edge = turns.floor().isEven ? 0 : mesh.rows - 1;
      final position = (turns % 1) * mesh.columns;
      final base = (position.floor() * mesh.rows + edge) * 2;
      final next = base + mesh.rows * 2;
      final point = Offset.lerp(
        Offset(mesh.positions[base], mesh.positions[base + 1]),
        Offset(mesh.positions[next], mesh.positions[next + 1]),
        position % 1,
      )!;
      final shine = .037 + .019 * math.sin(time * 1.8 + orbit * 2);
      canvas.save();
      canvas.translate(point.dx, point.dy);
      canvas.scale(shine);
      canvas.drawCircle(Offset.zero, 1, _spark);
      canvas.drawLine(
        const Offset(-1, 0),
        const Offset(1, 0),
        _spark..strokeWidth = .003 / shine,
      );
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OrbitPainter old) =>
      mesh != old.mesh || clock != old.clock;
}
