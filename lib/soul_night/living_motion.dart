import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'appearance.dart';
import 'living_stage.dart';
import 'v2_tokens.dart';

class LivingControl extends StatefulWidget {
  const LivingControl({
    super.key,
    required this.child,
    this.enabled = true,
    this.search = false,
    this.fixed = false,
    this.card = false,
    this.selected,
    this.onActivate,
  });
  final VoidCallback? onActivate;
  final Widget child;
  final bool enabled, search, card, fixed;
  final bool? selected;
  @override
  State<LivingControl> createState() => _LivingControlState();
}

class _LivingControlState extends State<LivingControl>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  ValueNotifier<Offset>? _pointer;
  Listenable _motion = kAlwaysDismissedAnimation;
  Offset _aim = Offset.zero;
  int? _held;
  bool _focused = false, _hovered = false, _active = false, _key = false;
  Widget? _idle;
  LivingClock? _stage;
  bool get _canStart =>
      widget.enabled &&
      _stage?.running == true &&
      TickerMode.getValuesNotifier(context).value.enabled;
  Color? _idleRim;
  bool get _pressed => _held != null || _key;
  double get _amount =>
      _active &&
          (_pressed || _hovered || _focused || _controller?.isAnimating == true)
      ? (_controller?.value ?? 0.0).clamp(-.85, 1.2)
      : 0.0;

  void _move(PointerEvent event) {
    final box = context.size;
    if (box == null || box.isEmpty) return;
    final local = event.localPosition;
    final aim = Offset(
      (2 * local.dx / box.width - 1).clamp(-1, 1),
      (2 * local.dy / box.height - 1).clamp(-1, 1),
    );
    if ((_aim - aim).distanceSquared <= .0005) return;
    _aim = aim;
    _pointer?.value = aim;
  }

  void _drive({double impulse = 0}) {
    if (_controller == null) _active = _canStart;
    if (!_active) return;
    final target = _pressed
        ? 1.0
        : _hovered || _focused
        ? -.34
        : 0.0;
    if (_controller == null) {
      setState(() {
        _controller = AnimationController.unbounded(vsync: this);
        _pointer = ValueNotifier(_aim);
        _motion = Listenable.merge([_controller, _pointer]);
      });
    }
    final spring = _controller!;
    spring.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 420, damping: 24),
        spring.value,
        target,
        (spring.velocity + impulse).clamp(-16, 16),
      ),
    );
  }

  void _release(PointerEvent event) {
    if (_held != event.pointer) return;
    _held = null;
    _drive(impulse: event is PointerCancelEvent ? 0 : -4);
  }

  void _reset() {
    _active = _hovered = _key = false;
    _held = null;
    _aim = Offset.zero;
    _pointer?.value = _aim;
    _controller?.stop();
    _controller?.value = 0;
  }

  @override
  void didUpdateWidget(LivingControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    _idle = null;
    if (oldWidget.selected != widget.selected) _drive(impulse: -8);
  }

  @override
  void dispose() {
    _controller?.dispose();
    _pointer?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stage = _stage = _controller == null
        ? LivingStage.clockOf(context)
        : LivingStage.of(context);
    if (stage == null) {
      if (_active) _reset();
      _focused = false;
      return widget.child;
    }
    final active = _controller == null
        ? _canStart
        : stage.running &&
              widget.enabled &&
              TickerMode.valuesOf(context).enabled;
    if (!active && _active) _reset();
    _active = active;
    final rim = context.glassAccent;
    if (_controller != null || _idleRim != rim) _idle = null;
    _idleRim = rim;
    if (_controller == null && !_focused) return _idle ??= _feedback(rim);
    return _feedback(rim);
  }

  Widget _feedback(Color rim) {
    final activate = widget.enabled ? widget.onActivate : null;
    return Focus(
      canRequestFocus: activate != null,
      skipTraversal: activate == null,
      onFocusChange: (value) {
        if (!mounted) return;
        setState(() {
          _focused = value;
          if (!value) _key = false;
        });
        _drive();
      },
      onKeyEvent: (node, event) {
        if (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter ||
            event.logicalKey == LogicalKeyboardKey.select ||
            event.logicalKey == LogicalKeyboardKey.space) {
          final held = _key;
          _key = event is! KeyUpEvent;
          _drive(impulse: _key ? 4 : -4);
          if (activate != null) {
            if (held && !_key) activate();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: MouseRegion(
        cursor: activate == null ? MouseCursor.defer : SystemMouseCursors.click,
        onEnter: (event) {
          if (!_canStart) return;
          _hovered = true;
          _move(event);
          _drive();
        },
        onHover: (event) {
          if (_active && _hovered) _move(event);
        },
        onExit: (event) {
          _hovered = false;
          _drive();
        },
        child: Listener(
          onPointerDown: (event) {
            if (!_canStart) return;
            _held = event.pointer;
            _move(event);
            _drive(impulse: 5);
          },
          onPointerMove: (event) {
            if (!_active || _held != event.pointer) return;
            if (!(Offset.zero & context.size!)
                .inflate(6)
                .contains(event.localPosition)) {
              _release(event);
            } else {
              _move(event);
            }
          },
          onPointerCancel: _release,
          onPointerUp: _release,
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _motion,
              child: CustomPaint(
                painter: _Lift(this, widget.card, _focused, rim),
                foregroundPainter: _Glint(this, widget.card),
                child: RepaintBoundary(child: widget.child),
              ),
              builder: (context, child) {
                final amount = _amount;
                final strength = widget.card ? .55 : 1.0;
                final tilt = amount.abs() * strength;
                final magnify = widget.search
                    ? 1.0
                    : 1 - .045 * strength * amount;
                final matrix = widget.fixed || amount == 0
                    ? Matrix4.identity()
                    : (Matrix4.identity()
                        ..setEntry(3, 2, -.0011)
                        ..translateByDouble(
                          _aim.dx * 5 * tilt,
                          _aim.dy * 4 * tilt + 3 * amount,
                          0,
                          1,
                        )
                        ..rotateX(-_aim.dy * .095 * tilt)
                        ..rotateY(_aim.dx * .105 * tilt)
                        ..scaleByDouble(magnify, magnify - .018 * tilt, 1, 1));
                return Transform(
                  alignment: Alignment.center,
                  transform: matrix,
                  transformHitTests: false,
                  child: child,
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _Lift extends CustomPainter {
  _Lift(this.control, this.card, this.focus, this.rim)
    : active = control._active,
      super(repaint: control._motion);
  final _LivingControlState control;
  final Color rim;
  final bool card, focus, active;
  Size? _size;
  late Path _path;
  late final _focusPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2
    ..color = rim;

  @override
  void paint(Canvas canvas, Size size) {
    final amount = control._amount;
    if (size.isEmpty || amount.abs() < .01 && !focus) return;
    if (_size != size) {
      _size = size;
      _path = Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            (Offset.zero & size).inflate(1),
            Radius.circular(card ? 24 : 40),
          ),
        );
    }
    if (amount.abs() >= .01) {
      canvas.save();
      canvas.translate(-control._aim.dx * 3, -control._aim.dy * 3);
      canvas.drawShadow(
        _path,
        PrismTokens.navy.withValues(alpha: math.min(.32, amount.abs() * .5)),
        6 - 3 * amount,
        true,
      );
      canvas.restore();
    }
    if (focus) canvas.drawPath(_path, _focusPaint);
  }

  @override
  bool shouldRepaint(_Lift oldDelegate) =>
      active != oldDelegate.active ||
      card != oldDelegate.card ||
      rim != oldDelegate.rim ||
      focus != oldDelegate.focus;
}

class _Glint extends CustomPainter {
  _Glint(this.control, this.card) : active = control._active;
  final _LivingControlState control;
  final bool card, active;
  static final _shader = const RadialGradient(
    colors: [Colors.white, Color(0x99aff8ff), Color(0x00ffcbf6)],
  ).createShader(const Rect.fromLTRB(-1, -1, 1, 1));
  late final _paint = Paint()
    ..style = PaintingStyle.stroke
    ..shader = _shader;
  Size? _size;
  Offset? _aim;
  late Offset _focus;
  late RRect _outline;

  @override
  void paint(Canvas canvas, Size size) {
    final amount = control._amount;
    if (size.isEmpty || amount.abs() < .01) return;
    final radius = size.longestSide;
    final aim = control._aim;
    if (size != _size || aim != _aim) {
      _size = size;
      _aim = aim;
      _focus = Alignment(aim.dx, aim.dy).withinRect(Offset.zero & size);
      _paint.strokeWidth = 2.4 / radius;
      _outline = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          -_focus.dx / radius,
          -_focus.dy / radius,
          size.width / radius,
          size.height / radius,
        ),
        Radius.circular((card ? 24 : 40) / radius),
      );
    }
    canvas.save();
    canvas.translate(_focus.dx, _focus.dy);
    canvas.scale(radius);
    canvas.drawRRect(
      _outline,
      _paint..color = Colors.white.withValues(alpha: amount.abs().clamp(0, 1)),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Glint oldDelegate) =>
      oldDelegate.active != active || oldDelegate.card != card;
}

class LivingEntry extends StatelessWidget {
  const LivingEntry({
    super.key,
    required this.child,
    this.index = 0,
    this.travel = 18,
  });
  final Widget child;
  final int index;
  final double travel;
  @override
  Widget build(BuildContext context) {
    final stage = LivingStage.clockOf(context);
    if (stage == null) return child;
    final active =
        LivingStage.tierOf(context) != LivingTier.reduced &&
        stage.running &&
        TickerMode.getValuesNotifier(context).value.enabled;
    final delay = (index % 7) * .065;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: active ? 0 : 1, end: 1),
      curve: Interval(delay, 1, curve: Curves.easeOutBack),
      duration: active ? const Duration(milliseconds: 470) : Duration.zero,
      child: child,
      builder: (context, value, body) => Transform(
        alignment: Alignment.center,
        transform: !active || value == 1
            ? Matrix4.identity()
            : (Matrix4.identity()
                ..setEntry(3, 2, -.001)
                ..translateByDouble(0, (1 - value) * travel, 0, 1)
                ..rotateX((1 - value) * .095)),
        child: body,
      ),
    );
  }
}

class LivingRouteMotion extends StatelessWidget {
  const LivingRouteMotion({super.key, required this.child, this.menuIndex});
  final int? menuIndex;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context)?.animation;
    if (route == null) return child;
    if (menuIndex case final index?) {
      if (context.prismStill) return child;
      final interval = Interval(
        (index % 7) * .065,
        1,
        curve: Curves.easeOutBack,
      );
      return SlideTransition(
        position: route
            .drive(CurveTween(curve: interval))
            .drive(Tween(begin: const Offset(.06, .18), end: Offset.zero)),
        transformHitTests: false,
        child: child,
      );
    }
    final still = context.prismStill || context.appearance?.living != true;
    return AnimatedBuilder(
      animation: route,
      child: child,
      builder: (context, body) {
        final phase = still
            ? 0.0
            : 1 - Curves.easeOutCubic.transform(route.value);
        return Transform(
          alignment: Alignment.bottomCenter,
          transform: phase == 0
              ? Matrix4.identity()
              : (Matrix4.identity()
                  ..setEntry(3, 2, -.0009)
                  ..translateByDouble(phase * 18, phase * 42, 0, 1)
                  ..rotateX(-.085 * phase)
                  ..rotateY(.065 * phase)),
          child: body,
        );
      },
    );
  }
}

class LivingChrome extends StatelessWidget {
  const LivingChrome({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (context.appearance?.living != true ||
        LivingStage.clockOf(context) != null) {
      return child;
    }
    return LivingStage(
      profileScene: context.nightscape ? 'night-chrome' : 'prism-chrome',
      requested: context.prismStill
          ? LivingTier.reduced
          : context.appearance?.livingTier,
      child: child,
    );
  }
}

class LivingOverlay extends StatelessWidget {
  const LivingOverlay({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) =>
      context.appearance?.living != true || LivingStage.clockOf(context) != null
      ? child
      : LivingStage(
          profileScene: context.nightscape ? 'night-overlay' : 'prism-overlay',
          requested: context.prismStill
              ? LivingTier.reduced
              : context.appearance?.livingTier,
          child: PrismLook(child: LivingRouteMotion(child: child)),
        );
}
