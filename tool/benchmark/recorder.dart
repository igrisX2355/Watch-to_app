import 'dart:developer';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:watchto/soul_night/frame_profile.dart';

class BenchmarkBinding extends WidgetsFlutterBinding {
  bool warmUpFrame = false;

  @override
  void handleBeginFrame(Duration? rawTimeStamp) {
    warmUpFrame = rawTimeStamp == null;
    super.handleBeginFrame(rawTimeStamp);
  }
}

class Recorder extends NavigatorObserver with WidgetsBindingObserver {
  final binding = WidgetsBinding.instance;
  final actions = <Map<String, Object?>>[];
  final frames = <List<Object>>[];
  final events = <List<Object>>[];
  final _pending = <int, (int, double, String)>{};
  final _unmatched = <List<int>>[];
  final _task = TimelineTask();
  int _active = -1;
  bool _recording = false;
  int missing = 0;

  ui.FlutterView get view => binding.platformDispatcher.views.single;

  void start() {
    _recording = true;
    binding.addObserver(this);
    binding.addTimingsCallback(_timings);
    binding.addPersistentFrameCallback((_) {
      if (!_recording || _active < 0) return;
      labelFrame(
        binding.platformDispatcher.frameData.frameNumber,
        warmUp:
            binding is BenchmarkBinding &&
            (binding as BenchmarkBinding).warmUpFrame,
      );
    });
  }

  void labelFrame(int number, {required bool warmUp}) {
    if (warmUp && _active == 0 && actions.first['name'] == 'startup') {
      mark('preVsyncWarmUp', number);
      return;
    }
    final previous = _pending[number];
    if (previous != null) _recordMissing(number, previous.$1);
    _pending[number] = (
      _active,
      view.display.refreshRate,
      profileFrameLabel(number),
    );
    if (_pending.length > 512) {
      final oldest = _pending.keys.first;
      _recordMissing(oldest, _pending.remove(oldest)!.$1);
    }
  }

  void _recordMissing(int number, int action) {
    if (action < 0) return;
    missing++;
    if (_unmatched.length < 32) _unmatched.add([action, number]);
  }

  void _timings(List<ui.FrameTiming> batch) {
    for (final frame in batch) {
      final stamp = _pending.remove(frame.frameNumber);
      if (stamp == null || stamp.$1 < 0) continue;
      frames.add([
        stamp.$1,
        frame.frameNumber,
        stamp.$2,
        stamp.$3,
        frame.timestampInMicroseconds(ui.FramePhase.vsyncStart),
        frame.vsyncOverhead.inMicroseconds,
        frame.buildDuration.inMicroseconds,
        frame.rasterDuration.inMicroseconds,
        frame.totalSpan.inMicroseconds,
      ]);
    }
  }

  void begin(String name, int iteration) {
    if (_active != -1) throw StateError('overlapping action');
    _active = actions.length;
    _task.start(name);
    actions.add({'name': name, 'iteration': iteration, 'start': Timeline.now});
  }

  void end() {
    actions.last['end'] = Timeline.now;
    _active = -1;
    _task.finish();
  }

  void mark(String kind, [num value = 0]) {
    if (_recording) events.add([_active, Timeline.now, kind, value]);
  }

  @override
  void didChangeMetrics() => mark('inset', view.viewInsets.bottom);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => mark(state.name);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    mark('push');
    if (route is TransitionRoute) {
      void statusListener(AnimationStatus status) {
        if (status == AnimationStatus.completed ||
            status == AnimationStatus.dismissed) {
          mark(status.name);
          if (status == AnimationStatus.dismissed)
            route.animation?.removeStatusListener(statusListener);
        }
      }

      route.animation?.addStatusListener(statusListener);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      mark('pop');

  Future<Map<String, Object>> finish() async {
    for (
      var attempt = 0;
      attempt < 20 && _pending.values.any((stamp) => stamp.$1 >= 0);
      attempt++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    _recording = false;
    binding.removeTimingsCallback(_timings);
    binding.removeObserver(this);
    _pending.forEach((number, stamp) => _recordMissing(number, stamp.$1));
    _pending.clear();
    return {
      'revision': const String.fromEnvironment('BENCH_REVISION'),
      'actions': actions,
      'events': events,
      'columns': [
        'action',
        'number',
        'hz',
        'scene',
        'vsync',
        'overhead',
        'ui',
        'raster',
        'span',
      ],
      'frames': frames,
      'missing': missing,
      'unmatchedActionFrames': _unmatched,
    };
  }
}
