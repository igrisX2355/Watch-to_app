import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/app.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/living_stage.dart';
import 'package:watchto/soul_night/liquid_mesh.dart';
import 'package:watchto/soul_night/prism_widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('automatic quality adapts with hysteresis and respects manual caps', () {
    final policy = LivingGovernor();
    expect(policy.tier, LivingTier.balanced);
    for (var index = 0; index < 12; index++) {
      policy.sample(24000, 16667);
    }
    expect(policy.tier, LivingTier.performance);
    for (var index = 0; index < 600; index++) {
      policy.sample(2800, 8333);
    }
    expect(policy.tier, LivingTier.ultra);
    policy.configure(LivingTier.rich);
    expect(policy.tier, LivingTier.rich);
    for (var index = 0; index < 20; index++) {
      policy.sample(11000, 8333);
    }
    expect(policy.tier.index, lessThan(LivingTier.rich.index));
    policy.configure(LivingTier.reduced);
    for (var index = 0; index < 300; index++) {
      policy.sample(2000, 16667);
    }
    expect(policy.tier, LivingTier.reduced);
  });

  test('mesh has depth, changes geometry and lighting, and reuses buffers', () {
    for (final tier in LivingTier.values) {
      final mesh = LiquidMesh(tier);
      mesh.project(0, Offset.zero, 0);
      final buffer = mesh.positions;
      final start = Float32List.fromList(buffer);
      final colors = Int32List.fromList(mesh.colors);
      expect(mesh.depth.any((value) => value < -.1), isTrue);
      expect(mesh.depth.any((value) => value > .1), isTrue);
      expect(mesh.triangleCount, greaterThan(300));
      mesh.project(1.25, const Offset(.6, -.4), 1);
      expect(mesh.positions, same(buffer));
      expect(mesh.positions, isNot(orderedEquals(start)));
      expect(mesh.colors, isNot(orderedEquals(colors)));
      expect(mesh.positions.every((value) => value.isFinite), isTrue);
      expect(
        mesh.indices
            .take(mesh.triangleCount * 3)
            .every((value) => value < mesh.colors.length),
        isTrue,
      );
    }
  });

  test('all referenced vertices are shaded again after a pose change', () {
    for (final tier in LivingTier.values) {
      final mesh = LiquidMesh(tier);
      for (var frame = 0; frame < 12; frame++) {
        mesh.colors.fillRange(0, mesh.colors.length, 0);
        mesh.project(frame * .8, Offset(frame.isEven ? 1 : -1, .8), frame / 12);
        final visible = mesh.indices.take(mesh.triangleCount * 3);
        expect(
          visible.every(
            (index) => mesh.colors[index].toUnsigned(32) >>> 24 == 255,
          ),
          isTrue,
        );
      }
    }
  });

  testWidgets(
    'live scene advances, stops under cover, background and disposal',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'displayName': 'Mira',
        AppearanceController.preferenceKey: jsonEncode({
          'experience': 'prismGlass',
          'livingTier': 'ultra',
        }),
      });
      await tester.pumpWidget(const WatchtoApp());
      await tester.pumpAndSettle();
      final clock = LivingStage.of(
        tester.element(find.byType(PrismSculpture)),
      )!;
      expect(clock.tier, LivingTier.ultra);
      final start = clock.seconds;
      await tester.pump(const Duration(milliseconds: 60));
      expect(clock.seconds, greaterThan(start));
      await tester.tap(find.byTooltip('Profile & preferences'));
      await tester.pumpAndSettle();
      expect(clock.running, isFalse);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(clock.running, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(clock.running, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(clock.running, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(clock.running, isFalse);
      expect(tester.binding.transientCallbackCount, 0);
    },
  );
}
