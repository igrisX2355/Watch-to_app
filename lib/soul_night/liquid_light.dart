import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'appearance.dart';
import 'frame_profile.dart';
import 'liquid_mesh.dart';
import 'living_stage.dart';

class LiquidLight extends StatefulWidget {
  const LiquidLight({super.key});
  @override
  State<LiquidLight> createState() => _LiquidLightState();
}

class _LiquidLightState extends State<LiquidLight> {
  static bool _warmed = false;
  final _dust = Float32List(LivingTier.ultra.dust * 2);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_warmed && LivingStage.of(context)?.running == true) {
      _warmed = true;
      unawaited(
        const _LiquidWarmUp().execute().catchError((Object error) {
          debugPrint('Liquid shader preflight unavailable: $error');
        }),
      );
    }
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: LivingPaint(
      retainPose: true,
      painter: (clock) => _Environment(clock, _dust),
    ),
  );
}

class _LiquidWarmUp extends ShaderWarmUp {
  const _LiquidWarmUp();
  @override
  Future<void> warmUpOnCanvas(Canvas canvas) async {
    const area = Rect.fromLTWH(0, 0, 100, 100);
    canvas.drawRect(area, Paint()..shader = _halo.createShader(area));
    canvas.drawOval(area, Paint()..shader = _spectrum.createShader(area));
    LiquidSculpturePainter(
      LiquidMesh(LivingTier.performance),
      null,
    ).paint(canvas, size);
  }
}

const _halo = RadialGradient(
  colors: [Color(0x9cffffff), Color(0x44aaffff), Color(0x00edbeff)],
);
const _spectrum = LinearGradient(
  colors: [
    Color(0x006edcff),
    Color(0x8fffd3ed),
    Color(0xfaffffff),
    Color(0x99a7faff),
    Color(0x009ccaff),
  ],
);

class _Environment extends CustomPainter {
  _Environment(this.clock, this.dust) : super(repaint: clock);
  final LivingClock? clock;
  final Float32List dust;
  final _paint = Paint();
  final _wave = Path();
  static const _unitGlow = Rect.fromLTRB(-1, -1, 1, 1);
  final _glowPaint = Paint()..shader = _halo.createShader(_unitGlow);
  double _bandWidth = 0;
  late ui.Shader _bandShader;
  late final _points = [
    for (final tier in LivingTier.values)
      Float32List.sublistView(dust, 0, tier.dust * 2),
  ];
  static final _crystal = Path()
    ..moveTo(0, -1)
    ..lineTo(1, 0)
    ..lineTo(0, 1)
    ..lineTo(-1, 0)
    ..close();
  static final _facets = Path.from(_crystal)
    ..moveTo(0, -1)
    ..lineTo(.24, .14)
    ..lineTo(1, 0)
    ..moveTo(.24, .14)
    ..lineTo(0, 1);

  @override
  void paint(Canvas canvas, Size size) {
    final source = clock;
    if (source == null || size.isEmpty) return;
    profilePaint();
    final time = source.seconds;
    final light = source.light;
    final pressure = source.pressure;
    final tier = source.tier;
    final area = Offset.zero & size;
    final center =
        area.center +
        Offset(light.dx * size.width * .44, light.dy * size.height * .44);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(size.shortestSide * (.58 + pressure * .2));
    canvas.drawOval(_unitGlow, _glowPaint);
    canvas.restore();
    if (_bandWidth != size.width) {
      _bandWidth = size.width;
      _bandShader = _spectrum.createShader(
        Rect.fromLTWH(0, -45, _bandWidth, 90),
      );
    }
    _paint
      ..style = PaintingStyle.stroke
      ..shader = _bandShader;
    for (var layer = 0; layer < 3; layer++) {
      final phase = time * (.19 + .08 * layer) + layer * 2.1;
      final shift = light * (10.0 + layer * 17);
      final height =
          size.height * (.26 + layer * .27 + .08 * math.sin(phase)) + shift.dy;
      final wave = 55 + pressure * 40 + 25 * math.cos(phase);
      final left = size.width * .52 * math.cos(phase);
      canvas.save();
      canvas.translate(left, height);
      _wave
        ..reset()
        ..moveTo(-80 - left, 0)
        ..cubicTo(
          size.width * .25 + shift.dx - left,
          -wave * 2,
          size.width * .62 - shift.dx - left,
          wave,
          size.width + 80 - left,
          -wave,
        );
      canvas.drawPath(
        _wave,
        _paint
          ..color = const Color(0x20ffffff)
          ..strokeWidth = 9 + pressure * 6,
      );
      canvas.drawPath(
        _wave,
        _paint
          ..color = const Color(0x72ffffff)
          ..strokeWidth = 1.2,
      );
      canvas.restore();
    }
    _paint
      ..shader = null
      ..style = PaintingStyle.fill;
    for (var index = 0; index < tier.dust; index++) {
      final plane = index % 3 + 1;
      dust[index * 2] =
          ((index * .61803 + .04 * math.sin(time * .35 + index)) * size.width +
              light.dx * plane * 13) %
          size.width;
      dust[index * 2 + 1] =
          (index * .4142 * size.height -
              time * (3 + plane * 3) +
              light.dy * plane * 13) %
          size.height;
    }
    final points = _points[tier.index];
    _paint.strokeCap = StrokeCap.round;
    canvas.drawRawPoints(
      ui.PointMode.points,
      points,
      _paint
        ..color = const Color(0x24faffff)
        ..strokeWidth = 6,
    );
    canvas.drawRawPoints(
      ui.PointMode.points,
      points,
      _paint
        ..color = const Color(0xd0ffffff)
        ..strokeWidth = 2,
    );
    for (var index = 0; index < tier.crystals; index++) {
      final phase = index * 8.3 + time * .44;
      final radius = 7.0 + (index % 4) * 6 + 3 * math.sin(phase);
      canvas.save();
      canvas.translate(dust[index * 2], dust[index * 2 + 1]);
      canvas.rotate(.65 * math.sin(phase));
      canvas.scale(radius * (.48 + .17 * math.cos(phase)), radius);
      canvas.drawPath(_crystal, _paint..color = const Color(0x35f6ffff));
      canvas.drawPath(
        _facets,
        _paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1 / radius
          ..color = const Color(0x8cffffff),
      );
      _paint.style = PaintingStyle.fill;
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Environment oldDelegate) => oldDelegate.clock != clock;
}

class LiquidEdge extends StatefulWidget {
  const LiquidEdge({
    super.key,
    required this.shape,
    required this.radius,
    this.facet = 0,
    this.child,
    this.enabled = true,
  });
  final ShapeBorder shape;
  final double radius;
  final double facet;
  final Widget? child;
  final bool enabled;

  @override
  State<LiquidEdge> createState() => _LiquidEdgeState();
}

class _LiquidEdgeState extends State<LiquidEdge> {
  static Future<ui.FragmentProgram?>? _loading;
  static ui.FragmentProgram? _program;
  ui.FragmentShader? _shader;

  static Future<ui.FragmentProgram?> _load() async {
    try {
      return _program = await ui.FragmentProgram.fromAsset(
        'shaders/liquid_edge.frag',
      );
    } catch (error) {
      debugPrint('Liquid edge using vector fallback: $error');
      return null;
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LivingPaint(
    retainPose: true,
    foreground: widget.child != null,
    child: widget.child,
    painter: (clock) {
      final source = widget.enabled ? clock : null;
      if (source != null) {
        _loading ??= _load();
      }
      return LiquidRim(
        source,
        widget.shape,
        radius: widget.radius,
        facet: widget.facet,
        shader: _lateShader,
      );
    },
  );

  ui.FragmentShader? _lateShader() => _shader ??= _program?.fragmentShader();
}

class LiquidRim extends CustomPainter {
  LiquidRim(this.clock, this.shape, {this.radius, this.shader, this.facet = 0})
    : super(repaint: clock);
  final double facet;
  final ui.FragmentShader? Function()? shader;
  final double? radius;
  RRect? _round;

  void _stroke(Canvas canvas, Paint paint) {
    final round = _round;
    if (round != null) {
      canvas.drawRRect(round, paint);
    } else {
      canvas.drawPath(_outline!, paint);
    }
  }

  final LivingClock? clock;
  final ShapeBorder shape;
  Path? _outline;
  Size? _size;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final source = clock;
    if (source == null || size.shortestSide < 6) return;
    profilePaint(rim: true);
    if (size != _size) {
      final rect = (Offset.zero & size).deflate(2);
      if (facet > 0) {
        _outline = shape.getOuterPath(rect);
      } else if (radius != null) {
        _round = RRect.fromRectAndRadius(rect, Radius.circular(radius!));
      } else if (shape is RoundedRectangleBorder) {
        _round = (shape as RoundedRectangleBorder).borderRadius
            .resolve(null)
            .toRRect(rect);
      } else {
        _outline = shape.getOuterPath(rect);
      }
      _size = size;
    }
    final phase = source.seconds * .84 + source.light.dx * 1.2;
    final shift = math.sin(phase) * .63 + .5;
    final lensWidth = source.tier.index >= LivingTier.balanced.index
        ? 10 + 4.5 * source.pressure
        : 0.0;
    final width = math.max(6.0, lensWidth + .5);
    final round = _round;
    final span = size.shortestSide - 4;
    if (span > 2 * width && radius != null) {
      final effect = shader?.call();
      if (effect != null) {
        final corner = facet > 0
            ? math.min(radius!, span / 3) * .854
            : math.min(radius!, span * .5);
        effect
          ..setFloat(0, size.width * .5)
          ..setFloat(1, size.height * .5)
          ..setFloat(2, corner)
          ..setFloat(3, shift)
          ..setFloat(4, source.pressure)
          ..setFloat(5, lensWidth)
          ..setFloat(6, math.min(facet, span / 3));
        _paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = round == null ? width * 2 : width
          ..color = Colors.white
          ..shader = effect;
        if (round == null) {
          canvas.drawPath(_outline!, _paint);
        } else {
          canvas.drawRRect(round.scaleRadii().deflate(width * .5), _paint);
        }
        return;
      }
    }
    final band = Rect.fromCenter(
      center: Offset(shift * size.width, size.height * .5),
      width: size.width * .69,
      height: size.height,
    );
    canvas.save();
    if (_round != null) {
      canvas.clipRRect(_round!);
    } else {
      canvas.clipPath(_outline!);
    }
    _paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 + 2 * source.pressure
      ..shader = null;
    final offset = .8 + source.pressure * 1.6;
    canvas.translate(-offset, offset);
    _stroke(canvas, _paint..color = const Color(0x6895eaff));
    canvas.translate(offset * 2, -offset * 2);
    _stroke(canvas, _paint..color = const Color(0x63ffb5de));
    canvas.translate(-offset, offset);
    if (source.tier.index >= LivingTier.balanced.index) {
      final bend = Offset((.5 - shift) * size.width * .34, source.light.dy * 8);
      final lens = band.shift(bend * (1 + source.pressure)).inflate(6);
      _paint
        ..shader = _spectrum.createShader(lens)
        ..color = const Color(0x30ffffff)
        ..strokeWidth = 20 + 9 * source.pressure;
      _stroke(canvas, _paint);
    }
    _paint.shader = _spectrum.createShader(band);
    _stroke(
      canvas,
      _paint
        ..strokeWidth = 11
        ..color = const Color(0x55ffffff),
    );
    _stroke(
      canvas,
      _paint
        ..strokeWidth = 4
        ..color = Colors.white,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(LiquidRim oldDelegate) =>
      oldDelegate.clock != clock ||
      oldDelegate.shape != shape ||
      oldDelegate.facet != facet ||
      oldDelegate.radius != radius;
}
