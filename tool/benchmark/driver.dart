import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show HitTestResult;
import 'package:flutter/material.dart';
import 'package:watchto/soul_night/living_choice.dart';
import 'package:watchto/soul_night/prism_widgets.dart';

import 'recorder.dart';

class Driver {
  Driver(this.recorder, {this.external = false});
  final Recorder recorder;
  final bool external;
  int _pointer = 0;
  int iteration = 0;

  Offset? locate(String target, {bool selected = false}) {
    Offset? result;
    void visit(Element element) {
      final widget = element.widget;
      if (widget is Offstage && widget.offstage) return;
      if ((widget is PrismAction &&
              widget.label == target &&
              (!selected || widget.selected == true)) ||
          (widget is LivingChoice &&
              widget.label == target &&
              (!selected || widget.selected)) ||
          !selected &&
              (widget is Tooltip && widget.message == target ||
                  widget is Text && widget.data == target ||
                  widget is TextField && target == 'composer' ||
                  widget is IconButton && widget.tooltip == target)) {
        final box = element.findRenderObject();
        if (box is RenderBox &&
            box.attached &&
            box.hasSize &&
            !box.size.isEmpty) {
          final center = box.localToGlobal(box.size.center(Offset.zero));
          final hit = HitTestResult();
          recorder.binding.renderViews.first.hitTest(hit, position: center);
          if (hit.path.any((entry) => entry.target == box)) result = center;
        }
      }
      element.visitChildren(visit);
    }

    recorder.binding.rootElement!.visitChildren(visit);
    return result;
  }

  Future<void> _tap(Offset center, String name) async {
    final binding = recorder.binding;
    if (external) {
      final done = Completer<void>();
      void pointer(PointerEvent event) {
        if (event is PointerDownEvent && !done.isCompleted) {
          if ((event.position - center).distance > 8) {
            done.completeError(StateError('unexpected touch'));
            return;
          }
          recorder.begin(name, iteration);
          recorder.mark('pointerDown', event.timeStamp.inMicroseconds);
          done.complete();
        }
      }

      binding.pointerRouter.addGlobalRoute(pointer);
      try {
        final point = center * recorder.view.devicePixelRatio;
        debugPrintSynchronously(
          'WT_TAP ${point.dx.round()} ${point.dy.round()}',
        );
        await done.future.timeout(const Duration(seconds: 8));
      } finally {
        binding.pointerRouter.removeGlobalRoute(pointer);
      }
    } else {
      recorder.begin(name, iteration);
      final pointer = ++_pointer;
      binding.handlePointerEvent(
        PointerDownEvent(pointer: pointer, position: center),
      );
      await Future<void>.delayed(const Duration(milliseconds: 36));
      binding.handlePointerEvent(
        PointerUpEvent(pointer: pointer, position: center),
      );
    }
  }

  Future<void> action(
    String name,
    String target, {
    String? expect,
    int wait = 550,
  }) async {
    final point = locate(target);
    if (point == null) throw StateError('$name missing target: $target');
    await _tap(point, name);
    await Future<void>.delayed(Duration(milliseconds: wait));
    recorder.end();
    if (expect != null && locate(expect) == null)
      throw StateError('$name did not show $expect');
  }

  Future<void> keyboard() async {
    if (recorder.view.viewInsets.bottom != 0)
      throw StateError('unexpected keyboard');
    await action('ime.open', 'composer', wait: 900);
    if (recorder.view.viewInsets.bottom == 0)
      throw StateError('IME did not appear');
    if (external) {
      debugPrintSynchronously('WT_BACK');
    }
    recorder.begin('ime.close', iteration);
    if (!external) FocusManager.instance.primaryFocus?.unfocus();
    await Future<void>.delayed(const Duration(milliseconds: 900));
    recorder.end();
    if (recorder.view.viewInsets.bottom != 0)
      throw StateError('IME did not dismiss');
    FocusManager.instance.primaryFocus?.unfocus();
    await Future<void>.delayed(const Duration(milliseconds: 160));
  }

  Future<void> settings(String kind, {bool nested = false}) async {
    final menu = locate('More') != null;
    if (menu) await action('menu.open', 'More', expect: '$kind settings');
    final id = kind.toLowerCase();
    await action('$id.open', '$kind settings', expect: 'My appearance');
    if (nested) {
      await action('appearance.open', 'My appearance', expect: 'Close');
      await action('appearance.close', 'Close', expect: 'My appearance');
    }
    await action(
      '$id.close',
      'Close',
      expect: menu ? 'More' : '$kind settings',
    );
  }

  Future<void> social() async {
    for (final tab in ['People', 'Voice', 'Chat']) {
      await action('tab.$tab', tab);
      if (locate(tab, selected: true) == null)
        throw StateError('Tab not selected: $tab');
    }
    await action('picker.open', 'Reactions', expect: 'Cinema');
    await action('picker.category', 'Cinema', wait: 400);
    if (locate('Cinema', selected: true) == null || locate('Popcorn') == null) {
      throw StateError('Picker did not switch');
    }
    await action('picker.close', 'Close', expect: 'Reactions');
  }

  Future<void> browse() async {
    await action('queue.open', 'Queue', expect: 'Close');
    await action('queue.close', 'Close', expect: 'More');
    await action(
      'search.open',
      'Search & play in this room',
      expect: 'Close',
      wait: 1000,
    );
    await action('search.close', 'Close', expect: 'More', wait: 900);
  }

  Future<void> stall() async {
    recorder.begin('control.slow', iteration);
    recorder.binding.scheduleFrameCallback(
      (_) => sleep(const Duration(milliseconds: 55)),
    );
    await Future<void>.delayed(const Duration(milliseconds: 220));
    recorder.end();
  }

  Future<void> run(List<String> scenarios, int repeats) async {
    for (iteration = 0; iteration < repeats; iteration++) {
      for (final scenario in scenarios) {
        if (recorder.binding.lifecycleState != AppLifecycleState.resumed) {
          throw StateError('benchmark not foreground');
        }
        switch (scenario) {
          case 'keyboard':
            await keyboard();
          case 'player':
            await settings('Player');
          case 'nested':
            await settings('Player', nested: true);
          case 'room':
            await settings('Room');
          case 'social':
            await social();
          case 'browse':
            await browse();
          case 'slow':
            await stall();
          case 'idle':
            recorder.begin('idle', iteration);
            await Future<void>.delayed(const Duration(seconds: 60));
            recorder.end();
          default:
            throw ArgumentError(scenario);
        }
        recorder.mark('checkpoint');
      }
    }
  }
}
