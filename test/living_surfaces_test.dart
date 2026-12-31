import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/app.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/liquid_mesh.dart';
import 'package:watchto/soul_night/living_motion.dart';
import 'package:watchto/soul_night/living_stage.dart';
import 'package:watchto/soul_night/living_surfaces.dart';
import 'package:watchto/soul_night/prism_widgets.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/widgets/inputs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'dock motion repaints without rebuilding or laying out its child',
    (tester) async {
      final index = ValueNotifier(0);
      addTearDown(index.dispose);
      var layouts = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: LivingStage(
            child: Center(
              child: ValueListenableBuilder<int>(
                valueListenable: index,
                builder: (context, value, child) =>
                    LivingIndicator(index: value, rail: false, child: child!),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    layouts++;
                    return const SizedBox(width: 240, height: 52);
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      index.value = 2;
      await tester.pump();
      final initialLayouts = layouts;
      final indicator = find.descendant(
        of: find.byType(LivingIndicator),
        matching: find.byType(CustomPaint),
      );
      final painter = tester.widget<CustomPaint>(indicator).painter!;
      var paints = 0, builds = 0;
      debugOnProfilePaint = (object) {
        if (object is RenderCustomPaint && object.painter == painter) paints++;
      };
      debugOnRebuildDirtyWidget = (element, _) => builds++;
      try {
        for (var frame = 0; frame < 8; frame++) {
          await tester.pump(const Duration(microseconds: 8333));
        }
      } finally {
        debugOnRebuildDirtyWidget = null;
        debugOnProfilePaint = null;
      }
      expect(paints, 8);
      expect(builds, 0);
      expect(layouts, initialLayouts);
      index.value = 0;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 75));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  testWidgets('room loading shimmer fills loose column constraints', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Column(children: [LivingSkeleton()]),
      ),
    );
    expect(tester.getSize(find.byType(LivingPaint)).width, greaterThan(100));
  });
  const capture = ValueKey('living-root');
  Future<void> boot(
    WidgetTester tester, {
    double width = 390,
    double scale = 1,
    bool guest = false,
    LivingTier tier = LivingTier.rich,
  }) async {
    SharedPreferences.setMockInitialValues({
      if (!guest) 'displayName': 'Meera',
      AppearanceController.preferenceKey: jsonEncode({
        'experience': 'prismGlass',
        'livingTier': tier.name,
      }),
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 940);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      const RepaintBoundary(key: capture, child: WatchtoApp()),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  LivingClock current(WidgetTester tester) =>
      LivingStage.of(tester.element(find.byType(PrismSculpture).first))!;

  testWidgets(
    'quality menu selects all tiers, restores and honors accessibility without rewriting',
    (tester) async {
      await boot(tester);
      for (final tier in [...LivingTier.values, null]) {
        await tap(tester, find.byTooltip('Effects quality'));
        await tap(tester, find.text(tier?.label ?? 'Automatic').last);
        expect(current(tester).tier, tier ?? LivingTier.balanced);
        expect(current(tester).running, tier != LivingTier.reduced);
        expect(
          find.byType(BackdropFilter),
          findsNWidgets((tier?.blur ?? 8) > 0 ? 2 : 0),
        );
        final preferences = await SharedPreferences.getInstance();
        final restored = AppearanceController()..restore(preferences);
        expect(restored.livingTier, tier);
        restored.dispose();
      }
      final state = tester.widget<AppScope>(find.byType(AppScope)).notifier!;
      state.appearance.selectLivingTier(LivingTier.ultra);
      await tester.pumpAndSettle();
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpAndSettle();
      expect(current(tester).tier, LivingTier.reduced);
      expect(current(tester).running, isFalse);
      expect(state.appearance.livingTier, LivingTier.ultra);
      expect(find.byType(BackdropFilter), findsNothing);
    },
  );

  testWidgets(
    'spring can reverse, cancel and repeat with mouse, touch and keyboard',
    (tester) async {
      var calls = 0;
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LivingStage(
              child: Center(
                child: LivingControl(
                  child: TextButton(
                    focusNode: focus,
                    onPressed: () => calls++,
                    child: const Text('Test'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.byType(TextButton);
      final target = tester.getCenter(button);
      final transform = find
          .descendant(
            of: find.byType(LivingControl),
            matching: find.byType(Transform),
          )
          .first;
      double scale() =>
          tester.widget<Transform>(transform).transform.entry(0, 0);
      final gesture = await tester.startGesture(target + const Offset(12, 4));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(scale(), lessThan(1));
      expect(
        tester.widget<Transform>(transform).transform.entry(2, 0),
        isNot(0),
      );
      await gesture.cancel();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      final halfway = scale();
      final reverse = await tester.startGesture(target);
      await tester.pump();
      expect(scale(), closeTo(halfway, .005));
      await reverse.up();
      for (var index = 0; index < 5; index++) {
        await tester.tap(button);
        await tester.pump(const Duration(milliseconds: 32));
      }
      await tester.pumpAndSettle();
      expect(calls, 6);
      final mouse = await tester.createGesture(
        kind: ui.PointerDeviceKind.mouse,
      );
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(target + const Offset(12, 0));
      await tester.pumpAndSettle();
      expect(scale(), greaterThan(1));
      await mouse.removePointer();
      focus.requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(calls, 7);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  testWidgets(
    'hidden tab, scrolled mesh and inactive routes unsubscribe and resume',
    (tester) async {
      await boot(tester);
      final scope = current(tester);
      LiquidSculpturePainter sculpture() => tester
          .widgetList<CustomPaint>(
            find.byType(CustomPaint, skipOffstage: false),
          )
          .map((widget) => widget.painter)
          .whereType<LiquidSculpturePainter>()
          .first;
      final mesh = sculpture().mesh;
      expect(sculpture().clock, same(scope));
      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      scroll.jumpTo(32);
      await tester.pumpAndSettle();
      expect(sculpture().clock, same(scope));
      tester.view.physicalSize = const Size(390, 510);
      await tester.pumpAndSettle();
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.byType(PrismSculpture)).dy, lessThan(0));
      expect(sculpture().clock, isNull);
      scroll.jumpTo(0);
      tester.view.physicalSize = const Size(390, 940);
      await tester.pumpAndSettle();
      expect(sculpture().clock, same(scope));
      expect(sculpture().mesh, same(mesh));
      await tap(tester, find.text('Rooms').last);
      expect(sculpture().clock, isNull);
      await tap(tester, find.text('Explore'));
      expect(sculpture().clock, same(scope));
      final initialLight = scope.light.dx;
      final touch = await tester.startGesture(const Offset(295, 320));
      await tester.pump(const Duration(milliseconds: 40));
      expect(scope.pressure, greaterThan(.3));
      expect(scope.light.dx, greaterThan(initialLight));
      for (var step = 0; step < 6; step++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(scope.light.dx, closeTo(2 * 295 / 390 - 1, .03));
      await touch.cancel();
      for (var index = 0; index < 15; index++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(scope.pressure, lessThan(.01));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(scope.running, isFalse);
    },
  );

  testWidgets('secondary menu at double text and rapid tab reversal', (
    tester,
  ) async {
    await boot(tester, width: 320, scale: 2);
    expect(find.byTooltip('Effects quality').hitTestable(), findsOneWidget);
    final mouse = await tester.createGesture(
      kind: ui.PointerDeviceKind.mouse,
      buttons: 2,
    );
    await mouse.addPointer(location: Offset.zero);
    final target = tester.getCenter(find.byTooltip('Effects quality'));
    await mouse.moveTo(target);
    await tester.pumpAndSettle();
    await mouse.down(target);
    expect(current(tester).pressure, greaterThan(0));
    await mouse.up();
    await mouse.removePointer();
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNWidgets(6));
    await tap(tester, find.text('Performance').last);
    expect(current(tester).tier, LivingTier.performance);
    for (final label in ['Rooms', 'Style', 'Rooms', 'Explore']) {
      await tester.tap(find.text(label).last);
      await tester.pump(const Duration(milliseconds: 45));
    }
    await tester.pumpAndSettle();
    expect(find.text('GOOD'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('control-only stages sleep until a painter subscribes', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: LivingStage(child: LivingControl(child: Text('Idle'))),
      ),
    );
    final clock = LivingStage.of(tester.element(find.text('Idle')))!;
    expect(clock.running, isTrue);
    await tester.pump(const Duration(milliseconds: 100));
    expect(clock.seconds, 0);
    void paint() {}
    clock.addListener(paint);
    await tester.pump(const Duration(milliseconds: 100));
    expect(clock.seconds, greaterThan(0));
    clock.removeListener(paint);
    final last = clock.seconds;
    await tester.pump(const Duration(milliseconds: 100));
    expect(clock.seconds, last);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.binding.transientCallbackCount, 0);
  });

  for (final width in [320.0, 1024.0]) {
    testWidgets(
      'create join search controls and IME at $width with large text',
      (tester) async {
        await boot(tester, width: width, scale: 2);
        await tap(tester, find.text('Create a room').first);
        await tap(tester, find.text('Detect video'));
        expect(find.text('Paste a YouTube link to start.'), findsOneWidget);
        await tap(tester, find.text('Public'));
        await tap(tester, find.byType(WtSwitch).first);
        tester.view.viewInsets = const FakeViewPadding(bottom: 310);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        tester.view.viewInsets = const FakeViewPadding();
        await tester.pumpAndSettle();
        await tap(tester, find.byTooltip('Back'));
        await tap(tester, find.text('Join with code').first);
        await tap(tester, find.text('Find room'));
        expect(find.text('Enter a room code or invite link.'), findsOneWidget);
        await tap(tester, find.byTooltip('Back'));
        await tap(tester, find.text('Rooms').last);
        await tap(tester, find.text('Discover videos'));
        final field = find.byType(TextField);
        final before = tester.getSize(field).width;
        await tap(tester, field);
        expect(tester.getSize(field).width, greaterThan(before));
        await tester.enterText(field, 'Mira');
        await tester.pump();
        expect(find.byType(LivingSkeleton), findsOneWidget);
        await tester.enterText(field, 'ocean');
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.byType(LivingSkeleton), findsNothing);
        await tap(tester, find.text('Live'));
        await tap(tester, find.text('All'));
        final controller = tester.widget<TextField>(field).controller;
        tester.view.physicalSize = Size(width == 320 ? 1024 : 320, 800);
        await tester.pumpAndSettle();
        final results = tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byType(CustomScrollView),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .position;
        results.jumpTo(results.minScrollExtent);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(field).controller, same(controller));
        expect(tester.widget<TextField>(field).controller!.text, 'ocean');
        await tap(tester, find.byTooltip('Back'));
        final rooms = find.byKey(const PageStorageKey('prism-rooms'));
        expect(rooms, findsOneWidget);
        tester
            .state<ScrollableState>(
              find
                  .descendant(of: rooms, matching: find.byType(Scrollable))
                  .first,
            )
            .position
            .jumpTo(0);
        await tester.pumpAndSettle();
        expect(find.text('YOUR ROOMS'), findsOneWidget);
      },
    );
  }

  testWidgets('welcome field context menu, avatar, nested edit and return', (
    tester,
  ) async {
    await boot(tester, guest: true);
    await tap(tester, find.byTooltip('Avatar 3'));
    await tester.enterText(find.byType(TextField), 'Ari');
    await tester.longPress(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Start watching'));
    await tester.pump(const Duration(seconds: 1));
    await tap(tester, find.byTooltip('Profile & preferences'));
    await tap(tester, find.text('Edit profile'));
    expect(find.byType(AlertDialog), findsOneWidget);
    await tap(tester, find.byTooltip('Avatar 5'));
    await tap(tester, find.text('Cancel'));
    await tap(tester, find.byTooltip('Back'));
    expect(find.text('GOOD'), findsOneWidget);
  });

  testWidgets('raster movement and still parity in the real app', (
    tester,
  ) async {
    Directory('build/living').createSync(recursive: true);
    final font = File('/system/fonts/Roboto-Regular.ttf');
    if (font.existsSync()) {
      await (FontLoader('Roboto')..addFont(
            Future.value(ByteData.sublistView(font.readAsBytesSync())),
          ))
          .load();
    }
    await boot(tester, tier: LivingTier.ultra);
    Future<Uint8List> frame(String name) async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(capture),
      );
      final pixels = await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        return bytes!.buffer.asUint8List();
      });
      File('build/living/$name.png').writeAsBytesSync(pixels!);
      return pixels;
    }

    final first = await frame('lobby');
    for (var index = 0; index < 12; index++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(await frame('moving'), isNot(orderedEquals(first)));
    final state = tester.widget<AppScope>(find.byType(AppScope)).notifier!;
    state.appearance.selectLivingTier(LivingTier.reduced);
    await tester.pumpAndSettle();
    final still = await frame('still');
    await tester.pump(const Duration(milliseconds: 900));
    expect(await frame('still-later'), orderedEquals(still));
    state.appearance.selectLivingTier(LivingTier.rich);
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Effects quality'));
    await frame('menu');
    await tap(tester, find.text('Ultra'));
    await tap(tester, find.text('Create a room'));
    await frame('create');
    await tap(tester, find.byTooltip('Back'));
    await tap(tester, find.text('Join with code'));
    await frame('join');
    await tap(tester, find.byTooltip('Back'));
    await tap(tester, find.text('Rooms').last);
    await tap(tester, find.text('Discover videos'));
    await frame('search');
  }, skip: !const bool.fromEnvironment('LIVING_CAPTURE'));
}
