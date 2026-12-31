import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

void startFrameProfile() {
  if (!kProfileMode) return;
  final build = <int>[];
  final raster = <int>[];
  var overBudget = 0;
  var interval = 0;
  SchedulerBinding.instance.addTimingsCallback((frames) {
    final view = ui.PlatformDispatcher.instance.implicitView;
    if (view == null) return;
    final budget = (1e6 / view.display.refreshRate.clamp(1, 240)).round();
    if (interval != budget) {
      interval = budget;
      build.clear();
      raster.clear();
      overBudget = 0;
    }
    for (final frame in frames) {
      build.add(frame.buildDuration.inMicroseconds);
      raster.add(frame.rasterDuration.inMicroseconds);
      if (build.last > budget || raster.last > budget) overBudget++;
      if (build.length != 240) continue;
      build.sort();
      raster.sort();
      debugPrint(
        'SoulFrames n=240 budgetUs=$budget overBudget=$overBudget '
        'buildUsP50/95/99=${build[119]}/${build[227]}/${build[237]} '
        'rasterUsP50/95/99=${raster[119]}/${raster[227]}/${raster[237]}',
      );
      build.clear();
      raster.clear();
      overBudget = 0;
    }
  });
}
