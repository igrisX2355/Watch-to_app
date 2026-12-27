import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import 'appearance.dart';
import 'sky.dart';
import 'souls.dart';

enum Dance {
  heart,
  laugh,
  flame,
  party,
  clap,
  shock,
  faint,
  snack,
  trophy,
  spiral,
  boogie,
  nod,
}

Dance? choreography(String emoji) => switch (emoji) {
  '❤️' || '❤' || '💜' || '😍' => Dance.heart,
  '😂' || '🤣' => Dance.laugh,
  '🔥' => Dance.flame,
  '🎉' || '🥳' => Dance.party,
  '👏' => Dance.clap,
  '😮' || '🤯' => Dance.shock,
  '💀' => Dance.faint,
  '🍿' => Dance.snack,
  '🏆' => Dance.trophy,
  '💫' || '✨' => Dance.spiral,
  '💃' || '🕺' => Dance.boogie,
  '👍' || '💯' => Dance.nod,
  _ => null,
};

class SoulAnchor extends StatefulWidget {
  const SoulAnchor({
    super.key,
    required this.actor,
    required this.child,
    this.strip = false,
  });
  final String actor;
  final Widget child;
  final bool strip;
  @override
  State<SoulAnchor> createState() => _AnchorState();
}

class _AnchorState extends State<SoulAnchor> {
  _EffectsState? owner;
  int pulse = 0;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    owner = context.findAncestorStateOfType<_EffectsState>();
    owner?.anchors.add(this);
  }

  @override
  void deactivate() {
    owner?.anchors.remove(this);
    owner = null;
    super.deactivate();
  }

  void bump() => setState(() => pulse++);
  @override
  Widget build(BuildContext context) {
    if (pulse == 0 || !context.animateSouls) return widget.child;
    return TweenAnimationBuilder<double>(
      key: ValueKey(pulse),
      duration: const Duration(milliseconds: 310),
      tween: Tween(begin: 0, end: 1),
      child: widget.child,
      builder: (_, progress, child) => Transform.scale(
        scale: 1 - .16 * math.sin(progress * math.pi * 2),
        child: child,
      ),
    );
  }
}

class SoulEffectCoordinator extends StatefulWidget {
  const SoulEffectCoordinator({
    super.key,
    required this.room,
    required this.child,
  });
  final Room room;
  final Widget child;
  @override
  State<SoulEffectCoordinator> createState() => _EffectsState();
}

class _EffectsState extends State<SoulEffectCoordinator>
    with WidgetsBindingObserver {
  final anchors = <_AnchorState>{};
  final _last = <String, DateTime>{};
  final _active = <int, ({Offset origin, Dance dance, String symbol})>{};
  int _sequence = 0;
  StreamSubscription<Expression>? _subscription;
  bool _foreground = true;
  bool _still = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground && _active.isNotEmpty) setState(_active.clear);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final allowed =
        context.soulNight &&
        context.appearance!.enabled(SoulFeature.animations) &&
        context.appearance!.enabled(SoulFeature.reactions) &&
        TickerMode.valuesOf(context).enabled;
    if (_still != context.soulStill) {
      _still = context.soulStill;
      _active.clear();
    }
    if (!allowed) {
      _subscription?.cancel();
      _subscription = null;
      _active.clear();
    } else {
      _subscription ??= AppScope.of(context).expressions.listen(_onExpression);
    }
  }

  void _onExpression(Expression event) {
    final dance = choreography(event.emoji);
    if (!mounted ||
        !_foreground ||
        event.room != widget.room ||
        dance == null) {
      return;
    }
    final settings = context.appearance!;
    if (_active.length >= (settings.motion == SoulMotion.full ? 2 : 1)) return;
    final now = DateTime.now();
    _last.removeWhere((_, date) => now.difference(date).inMilliseconds >= 2800);
    if (_last.containsKey(event.actor)) return;
    final area = context.findRenderObject() as RenderBox?;
    if (area == null || !area.hasSize || area.size.height < 140) return;
    final valid = Rect.fromLTWH(0, 0, area.size.width, area.size.height - 64);
    var origin = Offset(28, valid.center.dy);
    _AnchorState? selected;
    for (final anchor in anchors) {
      if (anchor.widget.actor != event.actor || !anchor.mounted) continue;
      final box = anchor.context.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize || !box.attached) continue;
      final point = box.localToGlobal(
        box.size.center(Offset.zero),
        ancestor: area,
      );
      final viewport = Scrollable.maybeOf(anchor.context)?.context
          .findRenderObject();
      if (viewport is RenderBox &&
          !(Offset.zero & viewport.size).contains(
            box.localToGlobal(box.size.center(Offset.zero), ancestor: viewport),
          )) {
        continue;
      }
      if (!valid.contains(point) || !anchor.widget.strip && point.dy < 90) {
        continue;
      }
      origin = point;
      selected = anchor;
      if (!anchor.widget.strip) break;
    }
    _last[event.actor] = now;
    selected?.bump();
    setState(
      () => _active[++_sequence] = (
        origin: origin,
        dance: dance,
        symbol: event.emoji,
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.appearance!;
    final still = context.soulStill;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        for (final entry in _active.entries)
          Positioned.fill(
            key: ValueKey(entry.key),
            bottom: 64,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: ClipRect(
                  child: RepaintBoundary(
                    child: TweenAnimationBuilder<double>(
                      duration: Duration(milliseconds: still ? 320 : 2300),
                      tween: Tween(begin: 0, end: 1),
                      onEnd: () {
                        if (mounted) setState(() => _active.remove(entry.key));
                      },
                      builder: (_, progress, _) => CustomPaint(
                        key: ValueKey(still ? 'soul-highlight' : 'pip-flight'),
                        painter: _Flight(
                          entry.value.origin,
                          entry.value.dance,
                          entry.value.symbol,
                          entry.key,
                          progress,
                          still,
                          settings,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Flight extends CustomPainter {
  _Flight(
    this.origin,
    this.dance,
    this.symbol,
    this.sequence,
    this.progress,
    this.still,
    this.settings,
  );
  final Offset origin;
  final Dance dance;
  final String symbol;
  final int sequence;
  final double progress;
  final bool still;
  final AppearanceController settings;
  @override
  void paint(Canvas canvas, Size size) {
    if (still) {
      glow(canvas, origin, 30, const Color(0xffffd58a), .7);
      return;
    }
    if (size.shortestSide < 65) return;
    final elapsed = progress * 2300;
    final rise = Curves.easeOutBack.transform(
      ((elapsed - 120) / 430).clamp(0, 1),
    );
    final settle = Curves.easeInOut.transform(
      ((elapsed - 1650) / 440).clamp(0, 1),
    );
    final active = rise * (1 - settle);
    final phase = ((elapsed - 550) / 1100).clamp(0.0, 1.0) * math.pi * 2;
    final beat = math.sin(phase * 3);
    final sway = math.sin(phase * 2) * (sequence.isEven ? 1 : -1);
    final direction = origin.dx < size.width / 2 ? 1.0 : -1.0;
    final vertical = origin.dy < size.height / 2 ? 1.0 : -1.0;
    final travel = math.min(106.0, size.width * .34);
    final center =
        origin +
        Offset(
              direction * travel,
              vertical * math.min(size.height * .38, 102.0),
            ) *
            active;
    final move = switch (dance) {
      Dance.spiral => Offset.fromDirection(phase * 2, 30 * math.sin(phase / 2)),
      Dance.flame => Offset(sway * 42, -sway.abs() * 24),
      Dance.faint => Offset(0, -phase * 8),
      Dance.boogie || Dance.party => Offset(sway * 24, -beat.abs() * 19),
      Dance.laugh => Offset(beat * 10, -sway.abs() * 23),
      _ => Offset(sway * 5, beat * 6),
    };
    final position = center + move;
    final safe = Offset(
      position.dx.clamp(32, size.width - 32),
      position.dy.clamp(32, size.height - 32),
    );
    final sizeFactor =
        rise.clamp(0.0, 1.0) * (1 - ((elapsed - 2050) / 250).clamp(0.0, 1.0));
    final point = Offset.lerp(origin, safe, sizeFactor)!;
    final mood = switch (dance) {
      Dance.heart => Mood.love,
      Dance.faint => Mood.sleepy,
      Dance.shock => Mood.surprised,
      Dance.laugh || Dance.party => Mood.laughing,
      _ => Mood.wave,
    };
    final tilt = switch (dance) {
      Dance.faint => 1.5 * math.sin(phase / 2),
      Dance.laugh => phase,
      Dance.nod => beat * .14,
      _ => sway * .37,
    };
    final count = settings.motion == SoulMotion.full ? 16 : 8;
    final paint = Paint();
    for (var index = 0; index < count; index++) {
      final trail = (progress * 3 + index / count) % 1;
      final spark =
          point +
          Offset.fromDirection(index * 2.4 + progress * 2, 23 + trail * 28);
      final tint = [
        const Color(0xff70e5f5),
        const Color(0xffffd58a),
        const Color(0xffff98cc),
      ][index % 3];
      canvas.drawCircle(
        spark,
        2 * (1 - trail),
        paint..color = tint.withValues(alpha: sizeFactor * settings.intensity),
      );
    }
    canvas.save();
    canvas.translate(point.dx, point.dy);
    canvas.rotate(tilt);
    final scale =
        sizeFactor * (dance == Dance.shock ? 1 + .22 * math.sin(phase / 2) : 1);
    canvas.scale(scale * (1 - beat * .08), scale * (1 + beat * .08));
    canvas.translate(-29, -29);
    SoulPainter(
      Soul.pip,
      mood,
      settings.enabled(SoulFeature.winter),
      pose: beat,
      fiery: dance == Dance.flame,
    ).paint(canvas, const Size.square(58));
    final prop = _props.putIfAbsent(
      symbol,
      () => TextPainter(
        text: TextSpan(
          text: symbol,
          style: const TextStyle(
            fontSize: 18,
            fontFamilyFallback: ['NotoColorEmoji'],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(),
    );
    prop.paint(canvas, switch (dance) {
      Dance.trophy => const Offset(19, -12),
      Dance.snack || Dance.clap => Offset(20, 32 + beat * 4),
      _ => const Offset(41, 1),
    });
    canvas.restore();
  }

  static final _props = <String, TextPainter>{};
  @override
  bool shouldRepaint(_Flight old) =>
      progress != old.progress || old.still != still;
}
