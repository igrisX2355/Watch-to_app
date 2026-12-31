import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'appearance.dart';
import 'living_stage.dart';

class LiquidMesh {
  LiquidMesh(LivingTier tier) {
    final resolution = switch (tier) {
      LivingTier.performance => (72, 14, 18),
      LivingTier.balanced => (120, 20, 30),
      LivingTier.rich => (144, 32, 36),
      LivingTier.ultra => (216, 40, 36),
      LivingTier.reduced => (144, 24, 36),
    };
    columns = resolution.$1;
    rows = resolution.$2;
    final count = columns * rows;
    _world = Float32List(count * 5);
    _view = Float32List(count * 2);
    positions = Float32List(count * 2);
    colors = Int32List(count);
    depth = Float32List(count);
    indices = Uint16List(count * 6);
    _next = Int32List(count);
    _needed = Uint8List(count);
    _right = Uint16List(count);
    _below = Uint16List(count);
    for (var column = 0; column < columns; column++) {
      final longitude = column * 2 * math.pi / columns;
      for (var row = 0; row < rows; row++) {
        final latitude = row * 2 * math.pi / rows;
        final ridge = math.sin(resolution.$3 * longitude + 3 * latitude);
        final radius = .365 + .039 * ridge;
        final ring =
            .69 + .035 * math.cos(3 * longitude) + radius * math.cos(latitude);
        final index = column * rows + row;
        _right[index] = (index + rows) % count;
        _below[index] = row == rows - 1 ? index - rows + 1 : index + 1;
        final base = index * 5;
        _world[base] = ring * math.cos(longitude);
        _world[base + 1] = ring * math.sin(longitude);
        _world[base + 2] = radius * math.sin(latitude) * 1.1;
        _world[base + 3] = ridge;
        _world[base + 4] = math.sin(longitude * 2 + latitude);
      }
    }
  }

  late final int columns, rows;
  late final Float32List _world, _view, positions, depth;
  late final Int32List colors, _next;
  late final Uint8List _needed;
  late final Uint16List indices, _right, _below;
  final _buckets = Int32List(192);
  int triangleCount = 0;

  void project(double seconds, Offset light, double pressure) {
    final spin = seconds * .21 + light.dx * .26;
    final tilt = .96 + math.sin(seconds * .4) * .14 + light.dy * .24;
    final roll = -.56 + .09 * math.sin(seconds * .27) + light.dx * .12;
    final cosSpin = math.cos(spin), sinSpin = math.sin(spin);
    final cosTilt = math.cos(tilt), sinTilt = math.sin(tilt);
    final cosRoll = math.cos(roll), sinRoll = math.sin(roll);
    final wave = math.sin(seconds * 1.4) * .022 + .089 * pressure;
    final focal = 4.9 - pressure * .45;
    for (var index = 0; index < colors.length; index++) {
      final base = index * 5;
      final ripple = wave * _world[base + 4];
      final first = _world[base] * (1 + ripple);
      final second = _world[base + 1] * (1 - ripple);
      final third = _world[base + 2] + ripple;
      final horizontal = first * cosSpin - second * sinSpin;
      final vertical = first * sinSpin + second * cosSpin;
      final inclined = vertical * cosTilt - third * sinTilt;
      final distance = vertical * sinTilt + third * cosTilt;
      depth[index] = distance;
      final screenX = horizontal * cosRoll - inclined * sinRoll;
      final screenY = horizontal * sinRoll + inclined * cosRoll;
      final perspective = .37 * focal / (focal - distance);
      _view[index * 2] = screenX;
      _view[index * 2 + 1] = screenY;
      positions[index * 2] = .5 + screenX * perspective;
      positions[index * 2 + 1] = .46 + screenY * perspective;
    }

    final lampX = -.41 + light.dx * .75 + .15 * math.sin(seconds);
    final lampY = -.56 + light.dy * .66;
    final inverseLamp = 1 / math.sqrt(lampX * lampX + lampY * lampY + .81);
    _buckets.fillRange(0, _buckets.length, -1);
    _needed.fillRange(0, rows, 1);
    _needed.fillRange(rows, _needed.length, 0);
    for (var seam = rows; seam < _needed.length; seam += rows) {
      _needed[seam] = 1;
    }
    for (var index = 0; index < colors.length; index++) {
      final right = _right[index], below = _below[index];
      final firstX = _view[right * 2] - _view[index * 2];
      final firstY = _view[right * 2 + 1] - _view[index * 2 + 1];
      final firstZ = depth[right] - depth[index];
      final secondX = _view[below * 2] - _view[index * 2];
      final secondY = _view[below * 2 + 1] - _view[index * 2 + 1];
      final secondZ = depth[below] - depth[index];
      final normalX = firstY * secondZ - firstZ * secondY;
      final normalY = firstZ * secondX - firstX * secondZ;
      final normalZ = firstX * secondY - firstY * secondX;
      if (normalZ * (focal - depth[index]) >
          normalX * _view[index * 2] + normalY * _view[index * 2 + 1]) {
        _needed[right] = _needed[below] = _needed[_below[right]] = 1;
        final bucket = (96 + 36 * (depth[right] + depth[below])).round().clamp(
          0,
          _buckets.length - 1,
        );
        _next[index] = _buckets[bucket];
        _buckets[bucket] = index;
      } else if (_needed[index] == 0) {
        continue;
      }
      final inv =
          1 /
          math.sqrt(
            normalX * normalX + normalY * normalY + normalZ * normalZ + 1e-14,
          );
      final diffuse =
          ((normalX * lampX + normalY * lampY + normalZ * .9) *
                  inv *
                  inverseLamp)
              .clamp(0.0, 1.0);
      final shine = diffuse * diffuse * diffuse * diffuse;
      final facet = _world[index * 5 + 3];
      final specular = 106 * shine * shine * shine + 16 * facet;
      final brightness = .78 + diffuse * .22 + .08 * depth[index];
      final pearl = _world[index * 5 + 4] * .67 + normalX * inv * .5;
      final warmth = (_view[index * 2] * .84 - .3 * _view[index * 2 + 1]).clamp(
        0.0,
        1.0,
      );
      final red = ((187 + 61 * pearl + 84 * warmth) * brightness + specular)
          .round()
          .clamp(0, 255);
      final green =
          ((179 - 46 * pearl + 21 * normalY * inv) * brightness + specular)
              .round()
              .clamp(0, 255);
      final blue = ((252 - 64 * warmth - 19 * pearl) * brightness + specular)
          .round()
          .clamp(0, 255);
      colors[index] = 0xff000000 | (red << 16) | (green << 8) | blue;
    }
    var cursor = 0;
    for (final head in _buckets) {
      for (var index = head; index >= 0; index = _next[index]) {
        final right = _right[index], below = _below[index];
        indices[cursor++] = index;
        indices[cursor++] = right;
        indices[cursor++] = below;
        indices[cursor++] = right;
        indices[cursor++] = _below[right];
        indices[cursor++] = below;
      }
    }
    triangleCount = cursor ~/ 3;
  }
}

class LiquidSculpturePainter extends CustomPainter {
  LiquidSculpturePainter(this.mesh, this.clock) : super(repaint: clock);
  final LiquidMesh mesh;
  final LivingClock? clock;
  final _paint = Paint();
  static final _shadow = Paint()
    ..shader = ui.Gradient.radial(Offset.zero, .13 * 2.8, const [
      Color(0x44304482),
      Color(0x00304482),
    ]);
  static final _facet = Path()
    ..addPolygon(const [
      Offset(.68, .08),
      Offset(.86, .36),
      Offset(.62, .68),
      Offset(.51, .36),
    ], true);
  static final _ridge = Path()
    ..moveTo(.68, .08)
    ..lineTo(.7, .37)
    ..lineTo(.86, .36);
  static final _bounds = _facet.getBounds();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final time = clock?.seconds ?? 0;
    final light = clock?.light ?? Offset.zero;
    final pressure = clock?.pressure ?? 0;
    mesh.project(time, light, pressure);
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      mesh.positions,
      colors: mesh.colors,
      indices: Uint16List.sublistView(mesh.indices, 0, mesh.triangleCount * 3),
    );
    canvas.save();
    canvas.scale(size.width, size.height);
    canvas.save();
    canvas.translate(.5 - light.dx * .05, .83);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: .77 + pressure * .09,
        height: .13,
      ),
      _shadow,
    );
    canvas.restore();
    canvas.translate(
      light.dx * .028,
      light.dy * .025 + .016 * math.sin(time * .85),
    );
    canvas.drawVertices(vertices, BlendMode.dst, _paint..color = Colors.white);
    vertices.dispose();
    canvas.translate(
      .018 * math.sin(time * .63) + light.dx * .038,
      .025 * math.sin(time * .7) + light.dy * .032,
    );
    canvas.drawPath(
      _facet,
      _paint
        ..style = PaintingStyle.fill
        ..shader = LinearGradient(
          begin: Alignment(light.dx, -1),
          end: Alignment(-light.dx, 1),
          colors: const [
            Color(0x6affffff),
            Color(0x10c9ffff),
            Color(0x55ffc7fa),
          ],
        ).createShader(_bounds),
    );
    canvas.drawPath(
      _facet,
      _paint
        ..shader = null
        ..style = PaintingStyle.stroke
        ..strokeWidth = .002
        ..color = const Color(0xbaffffff),
    );
    canvas.drawPath(_ridge, _paint);
    _paint.style = PaintingStyle.fill;
    canvas.restore();
  }

  @override
  bool shouldRepaint(LiquidSculpturePainter oldDelegate) =>
      oldDelegate.mesh != mesh || oldDelegate.clock != clock;
}
