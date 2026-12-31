import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';

void startFrameProfile() {
  if (!kProfileMode) return;
  final build = <int>[];
  final raster = <int>[];
  final span = <int>[];
  final vsync = <int>[];
  final scheduler = SchedulerBinding.instance;
  GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
    if (event is! PointerDownEvent && event is! PointerUpEvent) return;
    final phase = event is PointerDownEvent ? 'down' : 'up';
    final timer = Stopwatch()..start();
    scheduler.addPostFrameCallback((_) {
      debugPrint(
        'SoulInput $phase dispatchToPostFrameUs=${timer.elapsedMicroseconds}',
      );
    });
  });
  var overBudget = 0;
  var interval = 0;
  scheduler.addTimingsCallback((frames) {
    final view = ui.PlatformDispatcher.instance.implicitView;
    if (view == null) return;
    final budget = (1e6 / view.display.refreshRate.clamp(1, 240)).round();
    if (interval != budget) {
      interval = budget;
      span.clear();
      vsync.clear();
      build.clear();
      raster.clear();
      overBudget = 0;
    }
    for (final frame in frames) {
      build.add(frame.buildDuration.inMicroseconds);
      raster.add(frame.rasterDuration.inMicroseconds);
      span.add(frame.totalSpan.inMicroseconds);
      vsync.add(frame.vsyncOverhead.inMicroseconds);
      if (build.last > budget || raster.last > budget) overBudget++;
      if (build.length != 240) continue;
      build.sort();
      raster.sort();
      span.sort();
      vsync.sort();
      debugPrint(
        'SoulFrames n=240 budgetUs=$budget overBudget=$overBudget '
        'buildUsP50/95/99=${build[119]}/${build[227]}/${build[237]} '
        'rasterUsP50/95/99=${raster[119]}/${raster[227]}/${raster[237]} '
        'spanUsP50/95/99=${span[119]}/${span[227]}/${span[237]} '
        'vsyncOverheadUsP50/95/99=${vsync[119]}/${vsync[227]}/${vsync[237]}',
      );
      span.clear();
      vsync.clear();
      build.clear();
      raster.clear();
      overBudget = 0;
    }
  });
}
