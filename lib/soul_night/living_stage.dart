import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'appearance.dart';

class LivingGovernor {
  LivingTier tier = LivingTier.balanced;
  LivingTier? _cap;
  int _late = 0, _spare = 0;

  void configure(LivingTier? requested) {
    if (requested == _cap) return;
    _cap = requested;
    tier = requested ?? LivingTier.balanced;
    _late = _spare = 0;
  }

  void sample(int busyMicros, int budgetMicros) {
    if (tier == LivingTier.reduced) return;
    _late = busyMicros > budgetMicros * .92
        ? _late + 1
        : math.max(0, _late - 1);
    _spare = busyMicros < budgetMicros * .58 ? _spare + 1 : 0;
    if (_late >= 8) {
      tier = LivingTier.values[math.max(1, tier.index - 1)];
      _late = 0;
    } else if (_spare >= 150) {
      tier = LivingTier
          .values[math.min((_cap ?? LivingTier.ultra).index, tier.index + 1)];
      _spare = 0;
    }
  }
}

class LivingClock extends ChangeNotifier {
  final governor = LivingGovernor();
  LivingClock? _pose;
  int _interval = 16667;
  LivingTier get tier => governor.tier;
  double seconds = 0, pressure = 0;
  Offset light = Offset.zero;
  Offset _target = Offset.zero;
  bool _down = false;
  bool _running = false;
  bool get running => _running;
  Timer? _wake;
  int? _frame;
  Duration? _previous;

  @override
  void addListener(VoidCallback listener) {
    final idle = !hasListeners;
    super.addListener(listener);
    if (idle && running) _request();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) _sleep();
  }

  void _sleep() {
    _wake?.cancel();
    _wake = null;
    if (_frame != null) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(_frame!);
    }
    _frame = null;
    _previous = null;
  }

  void point(Offset target, {bool? down}) {
    if (!running) return;
    _target = target;
    _down = down ?? _down;
    if (_down) pressure = math.max(.45, pressure);
    if (_wake != null && _frame == null && hasListeners) {
      _wake!.cancel();
      _request();
    }
  }

  void setActive(bool active, {bool freeze = false}) {
    if (!freeze && _pose != null) {
      if (active) {
        light = _pose!.light;
        pressure = _pose!.pressure;
      }
      _pose!.dispose();
      _pose = null;
    }
    if (active == _running) return;
    _running = active;
    if (active) {
      if (hasListeners) _request();
    } else {
      _sleep();
      if (freeze) {
        _pose = LivingClock()
          ..governor.configure(tier)
          ..seconds = seconds
          ..pressure = pressure
          ..light = light;
      }
      pressure = 0;
      _down = false;
      light = _target = Offset.zero;
    }
  }

  void _request() {
    _wake = null;
    _frame = SchedulerBinding.instance.scheduleFrameCallback((stamp) {
      _frame = null;
      if (!running) return;
      final elapsed = _previous == null
          ? .016
          : ((stamp - _previous!).inMicroseconds / 1e6).clamp(0.0, .08);
      _previous = stamp;
      seconds += elapsed;
      light += (_target - light) * (1 - math.exp(-elapsed * 11));
      pressure += ((_down ? 1 : 0) - pressure) * (1 - math.exp(-elapsed * 7));
      notifyListeners();
      if (running && hasListeners && _frame == null) {
        final target = _down || pressure > .1 ? 0 : tier.delayMs * 1000;
        final delay = math.max(1000, target - _interval + 500);
        _wake = Timer(Duration(microseconds: delay), _request);
      }
    });
  }

  @override
  void dispose() {
    setActive(false);
    super.dispose();
  }
}

class LivingStage extends StatefulWidget {
  const LivingStage({
    super.key,
    required this.child,
    this.requested,
    this.enabled = true,
  });
  final Widget child;
  final LivingTier? requested;
  final bool enabled;

  static LivingClock? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_StageScope>()?.clock;

  @override
  State<LivingStage> createState() => _LivingStageState();
}

class _StageScope extends InheritedWidget {
  const _StageScope(this.clock, this.tier, this.active, {required super.child});
  final LivingClock clock;
  final LivingTier tier;
  final bool active;
  @override
  bool updateShouldNotify(_StageScope oldWidget) =>
      oldWidget.clock != clock ||
      oldWidget.tier != tier ||
      oldWidget.active != active;
}

class _LivingStageState extends State<LivingStage> with WidgetsBindingObserver {
  final clock = LivingClock();
  bool _resumed = true, _visible = false, _listening = false;
  int _budget = 16667;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _resumed = state == null || state == AppLifecycleState.resumed;
  }

  void _timings(List<ui.FrameTiming> frames) {
    if (!clock.running || !mounted) return;
    final previous = clock.tier;
    for (final frame in frames) {
      clock.governor.sample(
        math.max(
          frame.buildDuration.inMicroseconds,
          frame.rasterDuration.inMicroseconds,
        ),
        _budget,
      );
    }
    if (previous != clock.tier) setState(() {});
  }

  void _sync() {
    final active =
        _visible &&
        _resumed &&
        widget.enabled &&
        clock.tier != LivingTier.reduced;
    clock.setActive(
      active,
      freeze: !active && widget.enabled && clock.tier != LivingTier.reduced,
    );
    if (_listening == active) return;
    _listening = active;
    if (active) {
      SchedulerBinding.instance.addTimingsCallback(_timings);
    } else {
      SchedulerBinding.instance.removeTimingsCallback(_timings);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    setState(() => _resumed = state == AppLifecycleState.resumed);
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_listening) SchedulerBinding.instance.removeTimingsCallback(_timings);
    clock.dispose();
    super.dispose();
  }

  void _pointer(PointerEvent event, {bool? down}) {
    final size = context.size;
    if (size == null || size.isEmpty) return;
    final local = event.localPosition;
    clock.point(
      Offset(
        (2 * local.dx / size.width - 1).clamp(-1, 1),
        (2 * local.dy / size.height - 1).clamp(-1, 1),
      ),
      down: down,
    );
  }

  @override
  Widget build(BuildContext context) {
    _budget = (1e6 / View.of(context).display.refreshRate.clamp(60, 120))
        .round();
    clock._interval = _budget;
    _visible =
        TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) != false;
    final still =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    clock.governor.configure(still ? LivingTier.reduced : widget.requested);
    _sync();
    return _StageScope(
      clock,
      clock.tier,
      clock.running,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerHover: _pointer,
        onPointerDown: (event) => _pointer(event, down: true),
        onPointerMove: _pointer,
        onPointerUp: (event) => _pointer(event, down: false),
        onPointerCancel: (_) => clock.point(Offset.zero, down: false),
        child: widget.child,
      ),
    );
  }
}

class _MenuStage extends ValueNotifier<bool> with WidgetsBindingObserver {
  _MenuStage()
    : super(
        WidgetsBinding.instance.lifecycleState == null ||
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      ) {
    WidgetsBinding.instance.addObserver(this);
  }

  final clock = LivingClock();
  int users = 0;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) clock.setActive(false);
    value = state == AppLifecycleState.resumed;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    clock.dispose();
    super.dispose();
  }
}

class LivingMenuScope extends StatefulWidget {
  const LivingMenuScope({super.key, required this.child, this.requested});
  final Widget child;
  final LivingTier? requested;

  @override
  State<LivingMenuScope> createState() => _LivingMenuScopeState();
}

class _LivingMenuScopeState extends State<LivingMenuScope> {
  static final _menus = Expando<_MenuStage>();
  ModalRoute<dynamic>? _route;
  _MenuStage? _stage;

  void _release() {
    final stage = _stage;
    if (stage != null && --stage.users == 0) {
      _menus[_route!] = null;
      stage.dispose();
    }
    _stage = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route == _route) return;
    _release();
    _route = route;
    if (route != null) {
      _stage = _menus[route] ??= _MenuStage();
      _stage!.users++;
    }
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stage = _stage;
    if (stage == null) return widget.child;
    final clock = stage.clock;
    clock.governor.configure(widget.requested);
    final visible = _route!.isCurrent && TickerMode.valuesOf(context).enabled;
    return ValueListenableBuilder<bool>(
      valueListenable: stage,
      child: widget.child,
      builder: (context, resumed, child) {
        clock.setActive(visible && resumed && clock.tier != LivingTier.reduced);
        return _StageScope(clock, clock.tier, clock.running, child: child!);
      },
    );
  }
}

class LivingPaint extends StatefulWidget {
  const LivingPaint({
    super.key,
    required this.painter,
    this.child,
    this.foreground = false,
    this.retainPose = false,
  });
  final CustomPainter Function(LivingClock? clock) painter;
  final Widget? child;
  final bool foreground;
  final bool retainPose;
  @override
  State<LivingPaint> createState() => _LivingPaintState();
}

class _LivingPaintState extends State<LivingPaint> {
  ScrollPosition? _position;
  bool _visible = true, _pending = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_measure);
      _position = position;
      _position?.addListener(_measure);
    }
    if (position != null) {
      MediaQuery.maybeSizeOf(context);
      MediaQuery.maybeViewInsetsOf(context);
      _measure();
    } else {
      _visible = true;
    }
  }

  void _measure() {
    if (_pending) return;
    _pending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pending = false;
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize || !box.attached) return;
      final viewport =
          Scrollable.maybeOf(context)?.context.findRenderObject() as RenderBox?;
      if (viewport == null || !viewport.hasSize) return;
      final visible =
          (box.localToGlobal(Offset.zero, ancestor: viewport) & box.size)
              .overlaps(Offset.zero & viewport.size);
      if (visible != _visible) setState(() => _visible = visible);
    });
  }

  @override
  void dispose() {
    _position?.removeListener(_measure);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stage = LivingStage.of(context);
    final live =
        _visible &&
        TickerMode.valuesOf(context).enabled &&
        stage?.running == true;
    final painter = widget.painter(
      live
          ? stage
          : widget.retainPose
          ? stage?._pose
          : null,
    );
    return RepaintBoundary(
      child: CustomPaint(
        painter: widget.foreground ? null : painter,
        foregroundPainter: widget.foreground ? painter : null,
        child: widget.child,
      ),
    );
  }
}
