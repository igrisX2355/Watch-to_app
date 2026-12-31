import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kProfileMode;
import 'package:flutter/scheduler.dart';

import 'appearance.dart';
import 'frame_profile.dart';

class LivingGovernor {
  LivingTier tier = LivingTier.balanced;
  LivingTier? _cap;
  int _late = 0, _spare = 0;

  double? _load;

  void configure(LivingTier? requested) {
    if (requested == _cap) return;
    _cap = requested;
    tier = requested ?? LivingTier.balanced;
    _late = _spare = 0;
    _load = null;
  }

  void sample(int busyMicros, int budgetMicros) {
    if (tier == LivingTier.reduced) return;
    final ratio = (busyMicros / budgetMicros).clamp(0.0, 2.0);
    final load = _load = .8 * (_load ?? ratio) + .2 * ratio;
    _late = load > .92 ? _late + 1 : math.max(0, _late - 1);
    _spare = load < .58 ? _spare + 1 : 0;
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

class _FrameHub {
  static final instance = _FrameHub();
  final _active = <LivingClock>{};
  List<LivingClock> _batch = const [];
  Timer? _wake;
  int? _frame;

  void attach(LivingClock clock) {
    if (!_active.add(clock)) return;
    _batch = _active.toList(growable: false);
    if (_active.length == 1) {
      SchedulerBinding.instance.addTimingsCallback(_timings);
    }
    _wake?.cancel();
    _request();
  }

  void detach(LivingClock clock) {
    if (!_active.remove(clock)) return;
    _batch = _active.toList(growable: false);
    if (_active.isNotEmpty) return;
    final scheduler = SchedulerBinding.instance;
    scheduler.removeTimingsCallback(_timings);
    if (_frame != null) scheduler.cancelFrameCallbackWithId(_frame!);
    _frame = null;
    _wake?.cancel();
    _wake = null;
  }

  void _timings(List<ui.FrameTiming> frames) {
    for (final clock in _batch) {
      final previous = clock.tier;
      for (final frame in frames) {
        clock.governor.sample(
          math.max(
            frame.buildDuration.inMicroseconds,
            frame.rasterDuration.inMicroseconds,
          ),
          clock._interval,
        );
      }
      if (clock.tier != previous) clock._tierChanged?.call();
    }
  }

  void _request() {
    _wake = null;
    _frame ??= SchedulerBinding.instance.scheduleFrameCallback(_tick);
  }

  void _tick(Duration stamp) {
    _frame = null;
    int? delay;
    for (final clock in _batch) {
      if (!clock.running || !clock._observed) continue;
      final remaining = clock._advance(stamp);
      delay = delay == null ? remaining : math.min(delay, remaining);
    }
    if (delay != null && _active.isNotEmpty && _frame == null) {
      _wake = Timer(Duration(microseconds: delay), _request);
    }
  }
}

class LivingClock extends ChangeNotifier {
  final governor = LivingGovernor();
  bool _frozen = false;
  int _interval = 16667;
  LivingTier get tier => governor.tier;
  double seconds = 0, pressure = 0;
  Offset light = Offset.zero;
  Offset _target = Offset.zero;
  bool _down = false;
  bool _running = false;
  bool get running => _running;
  VoidCallback? _tierChanged;
  Duration? _previous;
  bool get _observed => hasListeners;
  int get _period => tier.delayMs * 1000;

  @override
  void addListener(VoidCallback listener) {
    final idle = !hasListeners;
    super.addListener(listener);
    if (idle && running) _FrameHub.instance.attach(this);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) _sleep();
  }

  void _sleep() {
    _FrameHub.instance.detach(this);
    _previous = null;
  }

  void point(Offset target, {bool? down}) {
    if (!running) return;
    _target = target;
    _down = down ?? _down;
    if (_down) pressure = math.max(.45, pressure);
  }

  void setActive(bool active, {bool freeze = false}) {
    if (!active && !freeze) {
      pressure = 0;
      light = Offset.zero;
    }
    _frozen = !active && freeze && (_running || _frozen);
    if (active == _running) return;
    _running = active;
    if (active) {
      if (hasListeners) _FrameHub.instance.attach(this);
    } else {
      _sleep();
      _down = false;
      _target = Offset.zero;
    }
  }

  int _advance(Duration stamp) {
    final micros = _previous == null
        ? _interval
        : (stamp - _previous!).inMicroseconds;
    final delay = math.max(0, _period - _interval - 500);
    if (_previous != null && micros + _interval ~/ 2 < _period) {
      return math.max(0, delay - micros);
    }
    _previous = stamp;
    final elapsed = (micros / 1e6).clamp(0.0, .08);
    seconds += elapsed;
    light += (_target - light) * (1 - math.exp(-elapsed * 11));
    pressure += ((_down ? 1 : 0) - pressure) * (1 - math.exp(-elapsed * 7));
    notifyListeners();
    return delay;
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
    this.playbackScene = false,
    this.profileScene,
    this.enabled = true,
  });
  final Widget child;
  final LivingTier? requested;
  final bool playbackScene;
  final String? profileScene;
  final bool enabled;

  static LivingClock? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_StageScope>()?.clock;

  static LivingTier? tierOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_StageScope>(aspect: 'tier')
      ?.tier;

  static LivingClock? clockOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_StageScope>(aspect: 'clock')
      ?.clock;

  @override
  State<LivingStage> createState() => _LivingStageState();
}

class _StageScope extends InheritedModel<String> {
  const _StageScope(this.clock, this.tier, this.active, {required super.child});
  final LivingClock clock;
  final LivingTier tier;
  final bool active;
  @override
  bool updateShouldNotify(_StageScope oldWidget) =>
      oldWidget.clock != clock ||
      oldWidget.tier != tier ||
      oldWidget.active != active;

  @override
  bool updateShouldNotifyDependent(_StageScope old, Set<String> aspects) =>
      old.clock != clock || aspects.contains('tier') && old.tier != tier;
}

class _LivingStageState extends State<LivingStage> with WidgetsBindingObserver {
  final clock = LivingClock();
  bool _resumed = true, _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _resumed = state == null || state == AppLifecycleState.resumed;
    clock._tierChanged = () => setState(() {});
  }

  @override
  void didChangeMetrics() {
    clock._interval = _interval;
  }

  int get _interval =>
      (1e6 / View.of(context).display.refreshRate.clamp(60, 120)).round();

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
    if (kProfileMode) {
      profileScene(
        clock,
        active ? widget.profileScene : null,
        widget.playbackScene,
        clock.tier.name,
      );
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
    clock._tierChanged = null;
    if (kProfileMode) profileScene(clock, null, false, '');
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
    clock._interval = _interval;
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
    clock._interval =
        (1e6 / View.of(context).display.refreshRate.clamp(60, 120)).round();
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

class _ViewportBatch {
  static final _groups = Expando<_ViewportBatch>();
  static _ViewportBatch of(ScrollPosition position) =>
      _groups[position] ??= _ViewportBatch(position);

  _ViewportBatch(this.position);
  final ScrollPosition position;
  final members = <_LivingPaintState>{};
  bool pending = false;

  void add(_LivingPaintState member) {
    if (members.isEmpty) position.addListener(schedule);
    members.add(member);
  }

  void remove(_LivingPaintState member) {
    members.remove(member);
    if (members.isEmpty) position.removeListener(schedule);
  }

  void schedule() {
    if (pending) return;
    pending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      pending = false;
      if (members.isEmpty) return;
      final viewport =
          members.first._scrollable?.context.findRenderObject() as RenderBox?;
      if (viewport == null || !viewport.attached || !viewport.hasSize) return;
      final bounds = Offset.zero & viewport.size;
      for (final member in members) {
        member._measure(viewport, bounds);
      }
    });
  }
}

class _LivingPaintState extends State<LivingPaint> {
  _ViewportBatch? _batch;
  ScrollableState? _scrollable;
  bool _visible = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scrollable = Scrollable.maybeOf(context);
    final position = _scrollable?.position;
    if (position != _batch?.position) {
      _batch?.remove(this);
      _batch = position == null ? null : _ViewportBatch.of(position);
      _batch?.add(this);
    }
    if (position != null) {
      MediaQuery.maybeSizeOf(context);
      MediaQuery.maybeViewInsetsOf(context);
      _batch!.schedule();
    } else {
      _visible = true;
    }
  }

  void _measure(RenderBox viewport, Rect bounds) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return;
    final origin = box.localToGlobal(Offset.zero, ancestor: viewport);
    final visible = (origin & box.size).overlaps(bounds);
    if (visible != _visible) setState(() => _visible = visible);
  }

  @override
  void dispose() {
    _batch?.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stage = LivingStage.of(context);
    final live =
        _visible &&
        TickerMode.valuesOf(context).enabled &&
        stage?.running == true;
    final retained = widget.retainPose && _visible && stage?._frozen == true;
    final painter = widget.painter(live || retained ? stage : null);
    return RepaintBoundary(
      child: CustomPaint(
        painter: widget.foreground ? null : painter,
        foregroundPainter: widget.foreground ? painter : null,
        child: widget.child,
      ),
    );
  }
}
