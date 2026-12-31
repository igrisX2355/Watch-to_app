import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';

final _scenes = <Object, String>{};
final _labels = <int, String>{};
int _background = -1;
int _rim = -1;

String profileFrameLabel(int number) {
  final scene = _scenes.isEmpty ? 'other' : _scenes.values.last;
  return '$scene-bg${_background == number ? 1 : 0}-rim${_rim == number ? 1 : 0}';
}

void profileScene(Object owner, String? theme, bool cinema, String tier) {
  if (theme == null) {
    _scenes.remove(owner);
  } else {
    _scenes[owner] = '$theme-${cinema ? 'cinema' : 'browse'}-$tier';
  }
}

void profilePaint({bool rim = false}) {
  if (!kProfileMode) return;
  final number = ui.PlatformDispatcher.instance.frameData.frameNumber;
  if (rim) {
    _rim = number;
  } else {
    _background = number;
  }
}

void startFrameProfile() {
  if (!kProfileMode) return;
  final build = <int>[];
  final raster = <int>[];
  final span = <int>[];
  final vsync = <int>[];
  final scheduler = SchedulerBinding.instance;
  final groups = <String, List<int>>{};
  scheduler.addPersistentFrameCallback((_) {
    final number = ui.PlatformDispatcher.instance.frameData.frameNumber;
    _labels[number] = profileFrameLabel(number);
    if (_labels.length > 512) _labels.remove(_labels.keys.first);
  });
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
      groups.clear();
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
      final label = _labels.remove(frame.frameNumber) ?? 'unknown';
      final counts = groups.putIfAbsent(label, () => List.filled(5, 0));
      counts[0]++;
      if (build.last > budget) counts[1]++;
      if (raster.last > budget) counts[2]++;
      if (vsync.last > budget) counts[3]++;
      counts[4] += raster.last;
      if (build.last > budget || raster.last > budget) overBudget++;
      if (build.length != 240) continue;
      groups.forEach((label, counts) {
        debugPrint(
          'SoulScene $label n=${counts[0]} buildLate=${counts[1]} rasterLate=${counts[2]} vsyncLate=${counts[3]} rasterMeanUs=${counts[4] ~/ counts[0]}',
        );
      });
      groups.clear();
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
