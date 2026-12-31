import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/widgets/room_video_surface.dart';

import '../tool/benchmark/driver.dart';
import '../tool/benchmark/recorder.dart';
import '../tool/benchmark/room.dart';

void main() {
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
          expect(tester.state(find.byType(RoomVideoSurface)), same(player));
          expect(tester.takeException(), isNull);
        }
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump(const Duration(seconds: 1));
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
