import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/living_stage.dart';
import 'package:watchto/soul_night/nightscape_world.dart';

const _root = ValueKey('nightscape');
const _sky = NightscapeWorld();

Widget _frame(Widget child, {LivingTier? tier, bool enabled = true}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(
        key: _root,
        child: tier == null
            ? child
            : LivingStage(requested: tier, enabled: enabled, child: child),
      ),
    );

LivingClock _clock(WidgetTester tester) =>
    LivingStage.of(tester.element(find.byType(LivingPaint).first))!;

Future<Uint8List> _pixels(WidgetTester tester, [String? name]) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_root),
  );
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      if (name != null && const bool.fromEnvironment('NIGHTSCAPE_CAPTURE')) {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        Directory('build/nightscape').createSync(recursive: true);
        File('build/nightscape/$name.png')
            .writeAsBytesSync(png!.buffer.asUint8List());
      }
      return (await image.toByteData())!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  });
  return bytes!;
}

int _incandescent(Uint8List bytes) {
  var total = 0;
  for (var index = 0; index < bytes.length ~/ 2; index += 4) {
    if (bytes[index] > 194 && bytes[index + 1] < 110 && bytes[index + 2] < 86)
      total++;
  }
  return total;
}

void main() {
  if (const bool.fromEnvironment('NIGHTSCAPE_CAPTURE')) {
    setUp(() => NightscapeWorld.resetCapture(meteorSeed: 823));
  }
  testWidgets(
    'arrival ignites on first paint, falls across tier changes and never replays',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1080, 760);
      addTearDown(tester.view.reset);
      const launch = NightscapeWorld(arrival: true);
      await tester.pumpWidget(_frame(launch, tier: LivingTier.reduced));
      expect(_incandescent(await _pixels(tester)), 0);
      await tester.pumpWidget(_frame(launch, tier: LivingTier.ultra));
      expect(_incandescent(await _pixels(tester, 'entry')), greaterThan(15));
      final clock = _clock(tester);
      clock.seconds = 1.78;
      await tester.pump(const Duration(milliseconds: 55));
      final peak = await _pixels(tester, 'inferno');
      expect(_incandescent(peak), greaterThan(450));
      tester.view.physicalSize = const Size(480, 960);
      for (final tier in [
        LivingTier.rich,
        LivingTier.balanced,
        LivingTier.performance,
      ]) {
        await tester.pumpWidget(_frame(launch, tier: tier));
        await tester.pump(const Duration(milliseconds: 60));
        expect(
          _incandescent(await _pixels(tester, 'arrival-${tier.name}')),
          greaterThan(90),
        );
      }
      clock.seconds = 3.54;
      await tester.pump(const Duration(milliseconds: 55));
      expect(_incandescent(await _pixels(tester)), 0);
      clock.seconds = 4;
      await tester.pump(const Duration(milliseconds: 70));
      expect(_incandescent(await _pixels(tester)), 0);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(_frame(launch, tier: LivingTier.ultra));
      expect(_incandescent(await _pixels(tester, 'portrait')), 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'static fallback matches reduced; shared clock animates without rebuilding content',
    (tester) async {
      var builds = 0;
      final content = Builder(
        builder: (context) {
          builds++;
          return const Stack(
            children: [
              _sky,
              Center(child: NightscapeSoul(identity: 'Sol', size: 86)),
            ],
          );
        },
      );
      await tester.pumpWidget(_frame(content));
      final still = await _pixels(tester, 'still');
      await tester.pumpWidget(_frame(content, tier: LivingTier.reduced));
      expect(await _pixels(tester), orderedEquals(still));
      for (final tier in LivingTier.values.skip(1)) {
        await tester.pumpWidget(_frame(content, tier: tier));
        final first = await _pixels(tester);
        final before = builds;
        final clock = _clock(tester);
        expect(clock.tier, tier);
        clock.seconds = 13.75;
        await tester.pump(const Duration(milliseconds: 70));
        expect(await _pixels(tester, tier.name), isNot(orderedEquals(first)));
        expect(builds, before);
        clock.seconds = 69;
        await tester.pump(const Duration(milliseconds: 70));
      }
      await tester.pumpWidget(
        _frame(content, tier: LivingTier.rich, enabled: false),
      );
      expect(_clock(tester).running, isFalse);
      expect(await _pixels(tester), orderedEquals(still));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'covered scenery keeps its pose, resumes and releases its clock',
    (tester) async {
      Widget surface(bool visible) => TickerMode(
        enabled: visible,
        child: _frame(_sky, tier: LivingTier.rich),
      );
      await tester.pumpWidget(surface(true));
      final stage = _clock(tester);
      stage.seconds = 8.9;
      stage.point(const Offset(.7, -.3), down: true);
      await tester.pump(const Duration(milliseconds: 50));
      final scene = await _pixels(tester);
      await tester.pumpWidget(surface(false));
      expect(stage.running, isFalse);
      final paused = stage.seconds;
      await tester.pump(const Duration(seconds: 3));
      expect(stage.seconds, paused);
      expect(await _pixels(tester), orderedEquals(scene));
      await tester.pumpWidget(surface(true));
      await tester.pump(const Duration(milliseconds: 32));
      expect(stage.seconds, greaterThan(paused));
      expect(stage.seconds, lessThan(paused + .1));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(stage.running, isFalse);
    },
  );

  testWidgets(
    'identity, blink, voice and reaction change actual avatar pixels',
    (tester) async {
      Future<Uint8List> face(
        String identity, {
        bool speaking = false,
        bool excited = false,
        double level = 0,
      }) async {
        await tester.pumpWidget(
          _frame(
            Center(
              child: NightscapeSoul(
                identity: identity,
                size: 94,
                excited: excited,
                speaking: speaking,
                level: level,
              ),
            ),
          ),
        );
        return _pixels(tester);
      }

      final quiet = await face('Nia');
      expect(await face('Remy'), isNot(orderedEquals(quiet)));
      expect(await face('nia'), orderedEquals(quiet));
      expect(await face('Nia', excited: true), isNot(orderedEquals(quiet)));
      final whisper = await face('Nia', speaking: true, level: .03);
      expect(whisper, isNot(orderedEquals(quiet)));
      final loud = await face('Nia', speaking: true, level: 1);
      expect(loud, isNot(orderedEquals(whisper)));
      expect(await face('Nia', speaking: true, level: 2), orderedEquals(loud));
      expect(await face('Nia', level: double.nan), orderedEquals(quiet));
      await tester.pumpWidget(
        _frame(
          ColoredBox(
            color: const Color(0xff070913),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var row = 0; row < 3; row++)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var index = 0; index < 6; index++)
                        NightscapeSoul(
                          identity: 'orbit$index',
                          size: row == 0 ? 42 : 123,
                          excited: row == 2 && index.isEven,
                          speaking: row == 2 && index.isOdd,
                          level: row == 2 ? .7 : 0,
                        ),
                    ],
                  ),
              ],
            ),
          ),
          tier: LivingTier.ultra,
        ),
      );
      final awake = await _pixels(tester, 'souls');
      _clock(tester).seconds = 2.29;
      await tester.pump(const Duration(milliseconds: 16));
      expect(await _pixels(tester, 'blink'), isNot(orderedEquals(awake)));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'rapid press, cancel, resize, keyboard, covered route and pause release the stage',
    (tester) async {
      var taps = 0;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 600);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: LivingStage(
            requested: LivingTier.rich,
            child: Scaffold(
              body: Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => taps++,
                    ),
                  ),
                  _sky,
                  const Center(
                    child: NightscapeSoul(identity: 'Remy', size: 62),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final clock = _clock(tester);
      for (var index = 0; index < 4; index++) {
        await tester.tapAt(const Offset(400, 300));
        final pointer = await tester.startGesture(const Offset(145, 412));
        await tester.pump(const Duration(milliseconds: 42));
        expect(clock.pressure, greaterThan(0));
        await pointer.cancel();
        await tester.pump(const Duration(milliseconds: 45));
      }
      expect(taps, 4);
      tester.view.viewInsets = const FakeViewPadding(bottom: 165);
      await tester.pump();
      expect(tester.getSize(find.byType(NightscapeWorld)).height, 435);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const SizedBox.expand()),
      );
      await tester.pumpAndSettle();
      expect(clock.running, isFalse);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(clock.running, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(clock.running, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(clock.running, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(clock.running, isFalse);
      expect(tester.binding.transientCallbackCount, 0);
    },
  );
}
