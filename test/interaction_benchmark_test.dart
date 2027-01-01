import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/living_motion.dart';
import 'package:watchto/soul_night/prism_social_activity.dart';
import 'package:watchto/soul_night/prism_widgets.dart';
import 'package:watchto/widgets/chat_panel.dart';
import 'package:watchto/widgets/room_video_surface.dart';

import '../tool/benchmark/driver.dart';
import '../tool/benchmark/main.dart' as benchmark;
import '../tool/benchmark/recorder.dart';
import '../tool/benchmark/room.dart';

void main() {
  testWidgets('only the pre-vsync startup callback is exempt from timing', (
    tester,
  ) async {
    final recorder = Recorder()
      ..start()
      ..begin('startup', 0);
    recorder.labelFrame(-1, warmUp: true);
    recorder.labelFrame(2, warmUp: true);
    recorder.labelFrame(2, warmUp: false);
    recorder.labelFrame(4, warmUp: false);
    recorder.end();
    recorder.begin('ime.open', 0);
    recorder.labelFrame(-1, warmUp: true);
    recorder.end();
    final pending = recorder.finish();
    for (var step = 0; step < 20; step++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final output = await pending;
    expect(
      recorder.events.where((event) => event[2] == 'preVsyncWarmUp'),
      hasLength(2),
    );
    expect(output['missing'], 3);
    expect(output['unmatchedActionFrames'], [
      [0, 2],
      [0, 4],
      [1, -1],
    ]);
  });

  testWidgets('manual launch explains the idle state without running a room', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 240);
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('watchto-ready-');
      try {
        await benchmark.runBenchmark(directory);
        expect(await directory.list().isEmpty, isTrue);
      } finally {
        await directory.delete();
      }
    });
    await tester.pump();
    expect(find.text('Benchmark ready'), findsOneWidget);
    expect(find.textContaining('open Soul Watch'), findsOneWidget);
    expect(find.byType(RoomVideoSurface), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const benchmark.BenchmarkStatus(failed: true));
    expect(find.text('Benchmark stopped'), findsOneWidget);
    expect(find.text('Benchmark ready'), findsNothing);
  });

  for (final theme in [UiExperience.prismGlass, UiExperience.nightscape]) {
    testWidgets(
      '$theme benchmark reaches settings and handles interrupted insets',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 800);
        addTearDown(tester.view.reset);
        final room = BenchmarkRoom(theme, LivingTier.rich, 'none', '');
        final recorder = Recorder();
        final driver = Driver(recorder);
        await tester.pumpWidget(room.app(recorder));
        await tester.pump(const Duration(seconds: 3));
        await tester.pump();
        final player = tester.state(find.byType(RoomVideoSurface));
        final sceneSizes = <Size>{};
        final chatConfigurations = <Widget>{};
        final tabConfigurations = <Widget>{};
        final composerConfigurations = <Widget>{};
        expect(driver.locate('composer'), isNotNull);
        await tester.tapAt(driver.locate('composer')!);
        for (final inset in [
          0,
          24,
          75,
          153,
          237,
          300,
          251,
          120,
          184,
          300,
          201,
          65,
          0,
        ]) {
          tester.view.viewInsets = FakeViewPadding(bottom: inset.toDouble());
          await tester.pump(const Duration(microseconds: 8333));
          sceneSizes.add(tester.getSize(find.byType(PrismScene)));
          chatConfigurations.add(tester.widget(find.byType(ChatPanel)));
          composerConfigurations.add(tester.widget(find.byType(TextField)));
          tabConfigurations.add(
            tester.widget(
              find.byWidgetPredicate(
                (widget) => widget is PrismAction && widget.label == 'Chat',
              ),
            ),
          );
          expect(
            tester.getBottomLeft(find.byType(TextField)).dy,
            lessThanOrEqualTo(800 - inset),
          );
          expect(tester.state(find.byType(RoomVideoSurface)), same(player));
          expect(tester.takeException(), isNull);
        }
        expect(
          (
            sceneSizes.length,
            chatConfigurations.length,
            tabConfigurations.length,
          ),
          (1, 1, 1),
          reason: 'Insets must not resize the sky or recreate the dock and tab strip',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump(const Duration(seconds: 1));
        expect(composerConfigurations, hasLength(1));
        final baseline = tester.allElements.toSet();
        final settledAnimations = baseline
            .where(
              (element) =>
                  element.widget is LivingEntry ||
                  element.widget is LivingChange,
            )
            .toSet();
        expect(settledAnimations, isNotEmpty);
        final rebuilt = <Element>[];
        final previous = debugOnRebuildDirtyWidget;
        addTearDown(() => debugOnRebuildDirtyWidget = previous);
        debugOnRebuildDirtyWidget = (element, _) {
          if (settledAnimations.contains(element)) rebuilt.add(element);
        };
        for (final target in ['More', 'Player settings', 'Close']) {
          await tester.tapAt(driver.locate(target)!);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 16));
          await tester.pump(const Duration(seconds: 1));
          await tester.pump();
          expect(
            rebuilt,
            isEmpty,
            reason: '$target invalidated settled animations',
          );
          expect(tester.state(find.byType(RoomVideoSurface)), same(player));
        }
        debugOnRebuildDirtyWidget = previous;
        Object? failure;
        var finished = false;
        final run = driver
            .run(['nested', 'room', 'social', 'browse'], 1)
            .catchError((Object error) {
              failure = error;
            })
            .whenComplete(() => finished = true);
        for (var step = 0; step < 300 && !finished; step++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(finished, isTrue);
        await run;
        expect(failure, isNull, reason: '${recorder.actions.lastOrNull}');
        expect(tester.state(find.byType(RoomVideoSurface)), same(player));
        expect(
          recorder.actions.map((action) => action['name']),
          containsAll([
            'menu.open',
            'room.open',
            'player.open',
            'appearance.open',
            'picker.category',
          ]),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        room.dispose();
        await tester.pump(const Duration(seconds: 2));
      },
    );
  }
}
