import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/liquid_light.dart';
import 'package:watchto/soul_night/living_stage.dart';
import 'package:watchto/soul_night/living_motion.dart';
import 'package:watchto/soul_night/living_surfaces.dart';
import 'package:watchto/soul_night/nightscape_world.dart';
import 'package:watchto/soul_night/prism_widgets.dart';
import 'package:watchto/soul_night/texture_pool.dart';

void main() {
  testWidgets('shared textures are released only after the last user', (
    tester,
  ) async {
    final pool = TexturePool<int>();
    ui.Image bake() {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.red, BlendMode.src);
      final picture = recorder.endRecording();
      try {
        return picture.toImageSync(8, 8);
      } finally {
        picture.dispose();
      }
    }

    final image = pool.acquire(1, bake);
    expect(pool.acquire(1, bake), same(image));
    pool.release(1);
    expect(image.debugDisposed, isFalse);
    pool.release(1);
    expect(image.debugDisposed, isTrue);
    expect(pool.acquire(1, bake), isNot(same(image)));
    pool.release(1);
  });

  for (final cut in [false, true]) {
    testWidgets('resized glass shadows match the original blur for cut=$cut', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PrismPane(cut: cut, child: const SizedBox.expand()),
        ),
      );
      final decoration = tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: find.byType(PrismPane),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((widget) => widget.decoration)
          .whereType<ShapeDecoration>()
          .first;
      await tester.pumpWidget(const SizedBox());
      final cached = decoration.createBoxPainter(() {});
      final reference = ShapeDecoration(
        shape: decoration.shape,
        shadows: decoration.shadows,
      ).createBoxPainter(() {});
      await tester.runAsync(() async {
        final disabled = debugDisableShadows;
        debugDisableShadows = false;
        try {
          Future<Uint8List> pixels(BoxPainter painter, Size size) async {
            final recorder = ui.PictureRecorder();
            painter.paint(
              Canvas(recorder),
              const Offset(48, 48),
              ImageConfiguration(size: size),
            );
            final picture = recorder.endRecording();
            final image = await picture.toImage(540, 420);
            try {
              return (await image.toByteData())!.buffer.asUint8List();
            } finally {
              image.dispose();
              picture.dispose();
            }
          }

          for (final size in const [
            Size(351, 297),
            Size(192, 80),
            Size(116.5, 42.5),
            Size(298, 39),
            Size(60, 300),
            Size(444, 170),
          ]) {
            final actual = await pixels(cached, size);
            final expected = await pixels(reference, size);
            var total = 0, visible = 0;
            for (var index = 3; index < actual.length; index += 4) {
              if (actual[index] == 0 && expected[index] == 0) continue;
              total += (actual[index] - expected[index]).abs();
              visible++;
            }
            expect(visible, greaterThan(10000));
            expect(total / visible, lessThan(1.5));
          }
        } finally {
          debugDisableShadows = disabled;
          reference.dispose();
          cached.dispose();
        }
      });
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('perspective exists during motion, not after a cancelled press', (
    tester,
  ) async {
    const tree = LivingPage(
      active: true,
      child: LivingEntry(
        child: LivingControl(
          child: SizedBox.square(
            dimension: 80,
            child: ColoredBox(color: Colors.blue),
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: LivingStage(child: Center(child: tree)),
      ),
    );
    final matrices = find.descendant(
      of: find.byType(LivingPage),
      matching: find.byType(Transform),
    );
    bool flat() => tester
        .widgetList<Transform>(matrices)
        .every((widget) => widget.transform.isIdentity());
    expect(matrices, findsNWidgets(3));
    expect(flat(), isFalse);
    await tester.pump(const Duration(milliseconds: 600));
    expect(flat(), isTrue);
    final drag = await tester.startGesture(
      tester.getCenter(find.byType(LivingControl)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 70));
    expect(flat(), isFalse);
    await drag.cancel();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(flat(), isTrue);
  });

  testWidgets(
    'matching soul shells survive peer disposal and identity changes',
    (tester) async {
      Widget group(String name, int count) => MaterialApp(
        home: LivingStage(
          child: Row(
            children: [
              for (var index = 0; index < count; index++)
                NightscapeSoul(
                  identity: name,
                  size: 40,
                  speaking: true,
                  level: .6,
                ),
            ],
          ),
        ),
      );
      for (final name in ['Sol', 'Nia', 'Sol']) {
        await tester.pumpWidget(group(name, 3));
        await tester.pumpWidget(group(name, 1));
        await tester.pump(const Duration(milliseconds: 80));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  for (final cut in [false, true]) {
    testWidgets(
      'compiled edge preserves dispersion, light movement and a clear center cut=$cut',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: PrismPane(cut: cut, child: const SizedBox.expand()),
          ),
        );
        final shape = tester
            .widgetList<DecoratedBox>(
              find.descendant(
                of: find.byType(PrismPane),
                matching: find.byType(DecoratedBox),
              ),
            )
            .map((box) => box.decoration)
            .whereType<ShapeDecoration>()
            .first
            .shape;
        await tester.runAsync(() async {
          final program = await ui.FragmentProgram.fromAsset(
            'shaders/liquid_edge.frag',
          );
          final shader = program.fragmentShader();
          final clock = LivingClock();
          try {
            const size = Size(192, 84);
            Future<Uint8List> pixels(bool accelerated) async {
              final recorder = ui.PictureRecorder();
              final painter = LiquidRim(
                clock,
                shape,
                radius: 30,
                facet: cut ? 40 : 0,
                shader: accelerated ? () => shader : null,
              );
              painter.paint(Canvas(recorder), size);
              final picture = recorder.endRecording();
              final image = await picture.toImage(192, 84);
              try {
                return (await image.toByteData())!.buffer.asUint8List();
              } finally {
                image.dispose();
                picture.dispose();
              }
            }

            for (final tier in [LivingTier.performance, LivingTier.ultra]) {
              clock.governor.configure(tier);
              clock.seconds = 0;
              clock.pressure = 0;
              final first = await pixels(true);
              expect(first[(42 * 192 + 96) * 4 + 3], 0);
              expect(first[(3 * 192 + 96) * 4 + 3], greaterThan(180));
              for (final phase in [.1, .6, 1.0]) {
                clock.seconds = phase;
                clock.pressure = phase;
                final live = await pixels(true);
                final reference = await pixels(false);
                if (cut) expect(live[(5 * 192 + 186) * 4 + 3], 0);
                expect(live, isNot(orderedEquals(first)));
                var error = 0, visible = 0;
                for (var index = 3; index < live.length; index += 4) {
                  if (live[index] == 0 && reference[index] == 0) continue;
                  visible++;
                  for (var channel = 0; channel < 4; channel++) {
                    error +=
                        (live[index - channel] - reference[index - channel])
                            .abs();
                  }
                }
                expect(visible, greaterThan(1000));
                expect(error / (4 * visible), lessThan(16));
              }
            }
          } finally {
            clock.dispose();
            shader.dispose();
          }
        });
        expect(tester.takeException(), isNull);
      },
    );
  }
}
