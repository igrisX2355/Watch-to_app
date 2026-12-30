import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/app.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/living_motion.dart';
import 'package:watchto/soul_night/living_stage.dart';
import 'package:watchto/soul_night/living_surfaces.dart';
import 'package:watchto/soul_night/prism_cinema.dart';
import 'package:watchto/soul_night/prism_lobby.dart';
import 'package:watchto/soul_night/prism_widgets.dart';
import 'package:watchto/widgets/room_video_surface.dart';
import 'package:watchto/widgets/video_feed_view.dart';

import 'support/windows_prism_fonts.dart';
import 'windows_prism_room_test.dart' show roomHarness;

Future<void> _shortcut(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool reverse = false,
}) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (reverse) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (reverse) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump(const Duration(milliseconds: 32));
}

Future<void> _shell(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({
    'displayName': 'Windows',
    AppearanceController.preferenceKey: jsonEncode({
      'experience': 'prismGlass',
      'livingTier': 'rich',
    }),
  });
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1280, 900);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const WatchtoApp());
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadWindowsPrismFonts);

  windowsPrismTestWidgets(
    'island retains focus during resize and shortcut reversals',
    (tester) async {
      await _shell(tester);
      final dock = find.byType(PrismDock);
      final element = tester.element(dock);
      final clock = LivingStage.of(element)!;
      expect(clock.tier, LivingTier.rich);
      final indicator = find.byType(LivingIndicator);
      expect(tester.getTopLeft(indicator).dy, lessThan(100));
      for (final (width, reverse, expected) in [
        (767.0, false, 1),
        (768.0, true, 0),
        (320.0, true, 2),
        (1440.0, false, 0),
      ]) {
        await _shortcut(tester, LogicalKeyboardKey.tab, reverse: reverse);
        tester.view.physicalSize = Size(width, 900);
        await tester.pump(const Duration(milliseconds: 32));
        final current = tester.widget<PrismDock>(dock);
        expect(tester.element(dock), same(element));
        expect(current.index, expected);
        expect(current.focusNodes![expected].hasPrimaryFocus, isTrue);
        expect(
          tester.getTopLeft(indicator).dy,
          width < 768 ? greaterThan(600) : lessThan(100),
        );
      }
      await tester.pumpAndSettle();
      for (final (key, expected) in [
        (LogicalKeyboardKey.end, 2),
        (LogicalKeyboardKey.arrowRight, 0),
        (LogicalKeyboardKey.arrowLeft, 2),
        (LogicalKeyboardKey.home, 0),
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pump(const Duration(milliseconds: 40));
        expect(tester.widget<PrismDock>(dock).index, expected);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('GOOD'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(clock.running, isFalse);
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  windowsPrismTestWidgets(
    'discovery preserves desktop selection, focus and explicit resubmission',
    (tester) async {
      await _shell(tester);
      await tester.tap(find.text('Rooms').last);
      await tester.pumpAndSettle();
      final discover = find.text('Discover videos');
      await tester.ensureVisible(discover);
      await tester.pumpAndSettle();
      await tester.tap(discover);
      await tester.pumpAndSettle();
      final input = find.byType(EditableText);
      await tester.enterText(input, 'ocean');
      await tester.pumpAndSettle();
      final field = tester.widget<EditableText>(input);
      const editing = TextEditingValue(
        text: 'ocean',
        selection: TextSelection(baseOffset: 1, extentOffset: 3),
        composing: TextRange(start: 1, end: 4),
      );
      tester.testTextInput.updateEditingValue(editing);
      for (final width in [320.0, 1024.0, 480.0, 1280.0]) {
        tester.view.physicalSize = Size(width, 900);
        tester.view.viewInsets = FakeViewPadding(bottom: width < 600 ? 280 : 0);
        await tester.pumpAndSettle();
        expect(
          tester.widget<EditableText>(input).focusNode,
          same(field.focusNode),
        );
        expect(field.focusNode.hasPrimaryFocus, isTrue);
        expect(field.controller.value, editing);
      }
      for (final submission in [1, 2]) {
        await tester.showKeyboard(input);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(
          tester.widget<VideoFeedView>(find.byType(VideoFeedView)).submission,
          submission,
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets(
    'room hover, cancel and tier changes keep the player isolated',
    (tester) async {
      final state = await roomHarness(tester, width: 1440);
      state.activeRoom!.playing = false;
      state.appearance.selectLivingTier(LivingTier.ultra);
      await tester.pumpAndSettle();
      final player = find.byType(RoomVideoSurface);
      final original = tester.state(player);
      final revision = state.sourceRevision;
      final clock = LivingStage.of(tester.element(find.byType(PrismCinema)))!;
      expect(tester.widget<PrismScene>(find.byType(PrismScene)).living, isTrue);
      expect(
        find.ancestor(of: player, matching: find.byType(LivingControl)),
        findsNothing,
      );
      final theatre = find.byTooltip('Theatre');
      final control = find.ancestor(
        of: theatre,
        matching: find.byType(LivingControl),
      );
      final transform = find
          .descendant(of: control, matching: find.byType(Transform))
          .first;
      final point = tester.getCenter(theatre) + const Offset(10, 2);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      var builds = 0;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (element.widget is RoomVideoSurface || element.widget is PrismCinema) {
          builds++;
        }
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      await mouse.moveTo(point);
      await tester.pumpAndSettle();
      expect(clock.light.dx, greaterThan(0));
      expect(
        tester.widget<Transform>(transform).transform.entry(2, 0),
        isNot(0),
      );
      await mouse.down(point);
      await tester.pump(const Duration(milliseconds: 42));
      expect(clock.pressure, greaterThan(0));
      await mouse.cancel();
      await mouse.removePointer();
      for (var index = 0; index < 12; index++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      debugOnRebuildDirtyWidget = null;
      expect(builds, 0);
      expect(clock.pressure, lessThan(.1));
      expect(find.text('Chat'), findsOneWidget);
      for (final tier in LivingTier.values) {
        state.appearance.selectLivingTier(tier);
        await tester.pumpAndSettle();
        expect(clock.tier, tier);
        expect(clock.running, tier != LivingTier.reduced);
        expect(tester.state(player), same(original));
        expect(state.sourceRevision, revision);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      expect(clock.running, isFalse);
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  windowsPrismTestWidgets(
    'compact mouse drag reveals Queue without activating a tab',
    (tester) async {
      await roomHarness(tester, width: 320, height: 480, scale: 2);
      await tester.pumpAndSettle();
      final strip = find
          .byWidgetPredicate(
            (widget) =>
                widget is SingleChildScrollView &&
                widget.scrollDirection == Axis.horizontal,
          )
          .first;
      final viewport = tester.getRect(strip);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      final start = viewport.centerRight - const Offset(14, 0);
      await mouse.addPointer(location: start);
      await mouse.down(start);
      for (var step = 1; step <= 6; step++) {
        await mouse.moveTo(start - Offset(step * 38, 0));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await mouse.up();
      await mouse.removePointer();
      await tester.pumpAndSettle();
      expect(find.text('Queue').hitTestable(), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byType(PrismSheet), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets(
    'Ctrl+K, Escape and queue transfer activity without replacing room',
    (tester) async {
      final state = await roomHarness(tester, width: 1120);
      final cinema = find.byType(PrismCinema);
      final clock = LivingStage.of(tester.element(cinema))!;
      final player = tester.state(find.byType(RoomVideoSurface));
      await tester.enterText(find.byType(TextField), 'Unsent draft');
      await _shortcut(tester, LogicalKeyboardKey.keyK);
      await tester.pumpAndSettle();
      final search = find.byType(LivingSearch);
      final modal = LivingStage.of(tester.element(search))!;
      expect(clock.running, isFalse);
      expect(modal.running, isTrue);
      final field = find.descendant(
        of: search,
        matching: find.byType(EditableText),
      );
      expect(
        tester.widget<EditableText>(field).focusNode.hasPrimaryFocus,
        isTrue,
      );
      await tester.enterText(field, 'ocean');
      await tester.pump();
      expect(find.byType(LivingSkeleton), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(modal.running, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(clock.running, isFalse);
      expect(modal.running, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(modal.running, isFalse);
      expect(clock.running, isTrue);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Unsent draft',
      );
      await tester.tap(find.text('Queue'));
      await tester.pumpAndSettle();
      final queue = LivingStage.of(tester.element(find.byType(PrismSheet)))!;
      expect(queue.running, isTrue);
      expect(clock.running, isFalse);
      state.appearance.selectLivingTier(LivingTier.reduced);
      await tester.pumpAndSettle();
      expect(queue.running, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(PrismSheet), findsNothing);
      expect(tester.state(find.byType(RoomVideoSurface)), same(player));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.binding.transientCallbackCount, 0);
    },
  );
}
