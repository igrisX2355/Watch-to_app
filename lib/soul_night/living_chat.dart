import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../models/reaction_catalog.dart';
import '../state/app_state.dart';
import '../state/room_updates.dart';
import 'appearance.dart';
import 'celebrations.dart';
import 'living_stage.dart';
import 'nightscape_world.dart';
import 'v2_tokens.dart';

final _choices = reactionPacks.values
    .expand((pack) => pack.split(' '))
    .where((symbol) => symbol.isNotEmpty)
    .toSet();
final _pictograph = RegExp(
  r'\p{Extended_Pictographic}|\p{Regional_Indicator}|\u20e3',
  unicode: true,
);

bool isLivingReaction(String symbol) =>
    _choices.contains(symbol) ||
    choreography(symbol) != null ||
    symbol.characters.length == 1 && _pictograph.hasMatch(symbol);

class LivingChatAtmosphere extends StatefulWidget {
  const LivingChatAtmosphere({
    super.key,
    required this.room,
    required this.controller,
    required this.child,
  });

  final Room room;
  final TextEditingController controller;
  final Widget child;

  @override
  State<LivingChatAtmosphere> createState() => _LivingChatAtmosphereState();
}

class _LivingChatAtmosphereState extends State<LivingChatAtmosphere> {
  final _trail = _Trail();
  bool _night = false;
  StreamSubscription<Expression>? _events;
  AppState? _source;
  LivingClock? _clock, _stage;
  ModalRoute<dynamic>? _route;
  late String _text;

  @override
  void initState() {
    super.initState();
    _text = widget.controller.text;
    widget.controller.addListener(_edited);
  }

  @override
  void didUpdateWidget(LivingChatAtmosphere oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_edited);
      _text = widget.controller.text;
      widget.controller.addListener(_edited);
    }
    if (oldWidget.room != widget.room) _trail.clear();
  }

  void _edited() {
    if (_text == widget.controller.text) return;
    _text = widget.controller.text;
    _trail.typed = _text.isNotEmpty && _clock?.running == true
        ? _clock!.seconds
        : -1;
    if (_trail.typed >= 0) _trail.wake(_clock!);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final stage = LivingStage.of(context);
    _night = context.nightscape;
    _route = ModalRoute.of(context);
    final visible = TickerMode.valuesOf(context).enabled;
    final effects =
        stage != null &&
        stage.tier != LivingTier.reduced &&
        !PrismEffects.of(context).solid;
    _stage = stage;
    _clock = effects && visible ? stage : null;
    if (_clock?.running != true) _trail.clear();
    final source = effects && (visible || _route?.isCurrent == false)
        ? RoomUpdates.watch(context, RoomPart.layout)
        : null;
    if (source != _source) {
      _events?.cancel();
      _source = source;
      _events = source?.expressions.listen(_onExpression);
    }
  }

  void _onExpression(Expression event) {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (event.room != widget.room ||
        _route?.isCurrent == false ||
        lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      return;
    }
    final symbol = event.emoji;
    if (!isLivingReaction(symbol)) return;
    String? identity;
    if (_night) {
      identity = event.actor;
      for (final person in event.room.participants) {
        if (person.id == event.actor) {
          identity = person.avatarSeed;
          break;
        }
      }
    }
    _trail.emit(_stage!, event.actor == _source?.self?.id, symbol, identity);
  }

  bool _scroll(ScrollUpdateNotification event) {
    final clock = _clock;
    if (clock != null &&
        clock.running &&
        event.depth == 0 &&
        event.metrics.axis == Axis.vertical) {
      _trail.scrolled = clock.seconds;
      final range = event.metrics.maxScrollExtent;
      _trail.position = range > 0
          ? (event.metrics.pixels / range).clamp(0, 1)
          : 0;
      _trail.wake(clock);
    }
    return false;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_edited);
    _events?.cancel();
    _trail.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final night = context.nightscape;
    final color = Theme.of(context).colorScheme.primary;
    final enabled = _clock != null;
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: _scroll,
      child: LivingPaint(
        foreground: true,
        painter: (clock) =>
            _ChatPainter(enabled ? clock : null, _trail, color, night),
        child: RepaintBoundary(child: widget.child),
      ),
    );
  }
}

class _Trail extends ChangeNotifier {
  double typed = -1, scrolled = -1, position = 0;
  final bursts = List.generate(3, (_) => _Burst());
  _SparkBatch? _batch;
  _SparkBatch get batch => _batch ??= _SparkBatch();
  int cursor = 0;
  LivingClock? _clock;
  double _until = 0;

  void wake(LivingClock clock) {
    _until = clock.seconds + .87;
    if (_clock == clock) return;
    _clock?.removeListener(_tick);
    _clock = clock..addListener(_tick);
  }

  void _tick() {
    if (_clock!.seconds >= _until) clear();
    notifyListeners();
  }

  @override
  void dispose() {
    clear();
    _batch?.texture.dispose();
    for (final burst in bursts) {
      burst.companion?.dispose();
    }
    super.dispose();
  }

  void clear() {
    _clock?.removeListener(_tick);
    _clock = null;
    typed = scrolled = -1;
    for (final burst in bursts) {
      burst.start = -1;
    }
  }

  void emit(LivingClock clock, bool mine, String symbol, String? identity) {
    final burst = bursts[cursor++ % bursts.length];
    if (identity != null) (burst.companion ??= SoulCompanion()).react(identity);
    burst.start = clock.seconds;
    burst.mine = mine;
    burst.mood = choreography(symbol);
    burst.color = switch (burst.mood) {
      Dance.heart => const Color(0xfffd66ad),
      Dance.flame || Dance.laugh || Dance.snack => const Color(0xffff995f),
      Dance.shock || Dance.spiral => const Color(0xff34c8eb),
      _ => const Color(0xff997aff),
    };
    wake(clock);
  }
}

class _Burst {
  SoulCompanion? companion;
  double start = -1;
  bool mine = false;
  Dance? mood;
  Color color = Colors.transparent;
}

class _SparkBatch {
  static final shapes = [
    _ChatPainter._heart,
    _ChatPainter._nova,
    _ChatPainter._facet,
  ];
  final texture = _bake();
  final paint = Paint()..filterQuality = FilterQuality.low;
  final transforms = Float32List(23 * 4);
  final regions = Float32List(23 * 4);
  final colors = Int32List(23);

  static ui.Image _bake() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..translate(32, 32)
      ..scale(16);
    final white = Paint()..color = Colors.white;
    for (final shape in shapes) {
      canvas.drawPath(shape, white);
      canvas.translate(4, 0);
    }
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(64 * shapes.length, 64);
    } finally {
      picture.dispose();
    }
  }

  void set(
    int index,
    Offset point,
    double angle,
    double scale,
    int tile,
    int tint,
  ) {
    final slot = index * 4;
    final cosine = math.cos(angle) * scale / 16;
    final sine = math.sin(angle) * scale / 16;
    transforms[slot] = cosine;
    transforms[slot + 1] = sine;
    transforms[slot + 2] = point.dx - 32 * (cosine - sine);
    transforms[slot + 3] = point.dy - 32 * (cosine + sine);
    regions[slot] = tile * 64.0;
    regions[slot + 2] = (tile + 1) * 64.0;
    regions[slot + 3] = 64;
    colors[index] = tint;
  }

  void draw(Canvas canvas, int count) {
    canvas.drawRawAtlas(
      texture,
      count == 23
          ? transforms
          : Float32List.sublistView(transforms, 0, count * 4),
      count == 23 ? regions : Float32List.sublistView(regions, 0, count * 4),
      count == 23 ? colors : Int32List.sublistView(colors, 0, count),
      BlendMode.modulate,
      null,
      paint,
    );
  }
}

class _ChatPainter extends CustomPainter {
  _ChatPainter(this.clock, this.trail, this.color, this.night)
    : super(repaint: clock == null ? null : trail);

  final LivingClock? clock;
  final _Trail trail;
  final Color color;
  final bool night;
  final _brush = Paint()..strokeCap = StrokeCap.round;
  static final _rays = List.generate(
    24,
    (index) => Offset.fromDirection(
      index * 2.39996,
      28 + (index * 13 % 49).toDouble(),
    ),
  );
  static final _facet = Path()
    ..moveTo(0, -1.5)
    ..lineTo(1, 0)
    ..lineTo(0, 1.5)
    ..lineTo(-1, 0)
    ..close();
  static final _heart = Path()
    ..moveTo(0, 1.2)
    ..cubicTo(-2.7, -.6, -.97, -1.95, 0, -.7)
    ..cubicTo(.97, -1.95, 2.7, -.6, 0, 1.2)
    ..close();
  static final _nova = Path()
    ..moveTo(0, -1.7)
    ..quadraticBezierTo(.18, -.16, 1.35, 0)
    ..quadraticBezierTo(.18, .16, 0, 1.7)
    ..quadraticBezierTo(-.18, .16, -1.35, 0)
    ..quadraticBezierTo(-.18, -.16, 0, -1.7)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final stage = clock;
    if (stage == null || size.isEmpty) return;
    final time = stage.seconds;
    final tier = stage.tier.index;
    final width = size.width, height = size.height;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final scroll = (time - trail.scrolled) / .68;
    if (scroll < 1) {
      final center = Offset(width - 3, (height - 72) * (1 - trail.position));
      _brush
        ..strokeWidth = 3
        ..color = color.withValues(alpha: .58 * (1 - scroll));
      canvas.drawLine(center, center + const Offset(0, 24), _brush);
    }
    final typing = time - trail.typed;
    if (typing < .85) {
      for (var index = 0; index < 3; index++) {
        final beat = .5 + .5 * math.sin(typing * 16 - index * 1.5);
        _brush.color = color.withValues(
          alpha: (.4 + .55 * beat) * (1 - typing / .85),
        );
        canvas.drawCircle(
          Offset(width - 94 + 7 * index, height - 7 - beat * 3),
          1.6 + beat,
          _brush,
        );
      }
    }
    for (final burst in trail.bursts) {
      final phase = (time - burst.start) / .86;
      if (phase >= 1) continue;
      final sway = math.sin(phase * math.pi) * 17;
      final origin = Offset(
        burst.mine ? width - 24 - sway : 24 + sway,
        height - 74 - 48 * phase,
      );
      final radius = Curves.easeOutCubic.transform(phase);
      final alpha = 1 - phase * phase;
      if (night) {
        burst.companion?.draw(
          canvas,
          stage,
          Offset(burst.mine ? width - 12 : 12, origin.dy),
          phase,
        );
      }
      final count = tier * 6;
      if (count == 0) continue;
      final batch = trail.batch;
      final accent = night ? Colors.white : color;
      final primary = burst.color.withValues(alpha: alpha * .88);
      final even = primary.toARGB32();
      final odd = accent.withValues(alpha: alpha * .88).toARGB32();
      final halo = night && tier > 1
          ? burst.color.withValues(alpha: alpha * .23)
          : null;
      Offset? previous;
      for (var index = 0; index < count; index++) {
        final ray = _rays[index];
        final point = Offset(
          origin.dx + ray.dx * radius,
          origin.dy - ray.dy.abs() * radius,
        );
        if (night &&
            previous != null &&
            (point - previous).distanceSquared < 1800) {
          _brush
            ..strokeWidth = .8
            ..color = (index.isEven ? burst.color : accent).withValues(
              alpha: alpha * .38,
            );
          canvas.drawLine(previous, point, _brush);
        }
        previous = point;
        final scale = (1.5 + index % 3) * alpha;
        if (halo != null) {
          _brush.color = halo;
          canvas.drawCircle(point, scale * 2.1, _brush);
        }
        final heart = burst.mood == Dance.heart && index % 3 == 0;
        final angle = heart ? phase * .45 : index + phase * 4;
        final tile = heart
            ? 0
            : night
            ? 1
            : 2;
        if (index != 0) {
          batch.set(
            index - 1,
            point,
            angle,
            scale,
            tile,
            index.isEven ? even : odd,
          );
          continue;
        }
        canvas.save();
        canvas.translate(point.dx, point.dy);
        canvas.rotate(angle);
        canvas.scale(scale);
        canvas.drawPath(_SparkBatch.shapes[tile], _brush..color = primary);
        canvas.restore();
      }
      batch.draw(canvas, count - 1);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ChatPainter old) =>
      old.clock != clock ||
      old.trail != trail ||
      old.color != color ||
      old.night != night;
}
