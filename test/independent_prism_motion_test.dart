import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/living_motion.dart';
import 'package:watchto/soul_night/living_stage.dart';
import 'package:watchto/soul_night/prism_social_activity.dart';

const _openKey = ValueKey<String>('open-room-menu');
const _queueKey = ValueKey<String>('queue-item');
const _searchKey = ValueKey<String>('search-item');

Future<void> _mount(
  WidgetTester tester,
  List<String> events, {
  LivingTier tier = LivingTier.rich,
  bool disableAnimations = false,
  bool accessibleNavigation = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  final appearance = AppearanceController()
    ..experience = UiExperience.prismGlass
    ..selectLivingTier(tier);

  addTearDown(appearance.dispose);

  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

  await tester.pumpWidget(
    AppearanceScope(
      appearance: appearance,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: disableAnimations,
            accessibleNavigation: accessibleNavigation,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: LivingStage(
            requested: LivingTier.rich,
            child: Center(
              child: PopupMenuButton<String>(
                key: _openKey,
                requestFocus: true,
                onSelected: events.add,
                onCanceled: () => events.add('cancel'),
                itemBuilder: (context) => [
                  livingRoomMenuItem(
                    context,
                    index: 0,
                    value: 'search',
                    child: const Text('Search', key: _searchKey),
                  ),
                  livingRoomMenuItem(
                    context,
                    index: 1,
                    value: 'queue',
                    child: const Text('Queue', key: _queueKey),
                  ),
                ],
                child: const SizedBox(
                  width: 96,
                  height: 48,
                  child: Center(child: Text('More')),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<LivingClock> _open(WidgetTester tester) async {
  await tester.tap(find.byKey(_openKey));
  await tester.pumpAndSettle();

  expect(find.byType(LivingMenuScope), findsNWidgets(2));

  final clock = LivingStage.of(tester.element(find.byKey(_queueKey)))!;

  expect(LivingStage.of(tester.element(find.byKey(_searchKey))), same(clock));

  return clock;
}

Finder _menuSlides() => find.descendant(
  of: find.byType(LivingRouteMotion),
  matching: find.byType(SlideTransition),
);

Transform _queueTransform(WidgetTester tester) {
  final control = find.ancestor(
    of: find.byKey(_queueKey),
    matching: find.byType(LivingControl),
  );

  return tester.widget<Transform>(
    find.descendant(of: control, matching: find.byType(Transform)),
  );
}

Future<void> _advanceClock(WidgetTester tester) async {
  for (var frame = 0; frame < 4; frame++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));

  expect(tester.takeException(), isNull);
  expect(tester.binding.transientCallbackCount, 0);
}

void main() {
  testWidgets('popup clock suspends synchronously, resumes on the same route, '
      'and releases its pending work after Escape', (tester) async {
    final events = <String>[];
    await _mount(tester, events);

    final background = LivingStage.of(tester.element(find.byKey(_openKey)))!;
    final popup = await _open(tester);

    expect(background.running, isFalse);
    expect(popup.running, isTrue);
    expect(_menuSlides(), findsNWidgets(2));

    final route = ModalRoute.of(tester.element(find.byKey(_queueKey)))!;
    expect(route.isCurrent, isTrue);

    var ticks = 0;
    void countTick() => ticks++;
    popup.addListener(countTick);

    await _advanceClock(tester);
    expect(ticks, greaterThan(0));
    expect(popup.seconds, greaterThan(0));

    popup.point(const Offset(.7, -.4), down: true);
    expect(popup.pressure, greaterThan(0));

    final binding = tester.binding;
    try {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);

      expect(popup.running, isFalse);
      expect(popup.pressure, 0);
      expect(popup.light, Offset.zero);

      await tester.pump();

      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);

      final frozenSeconds = popup.seconds;
      final frozenTicks = ticks;

      await tester.pump(const Duration(seconds: 2));

      expect(popup.seconds, frozenSeconds);
      expect(ticks, frozenTicks);
      expect(background.running, isFalse);
      expect(events, isEmpty);

      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();

      expect(popup.running, isFalse);
      expect(ticks, frozenTicks);
    } finally {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
    }

    expect(popup.running, isTrue);
    expect(background.running, isFalse);
    expect(ModalRoute.of(tester.element(find.byKey(_queueKey))), same(route));
    expect(LivingStage.of(tester.element(find.byKey(_queueKey))), same(popup));

    final resumedSeconds = popup.seconds;
    final resumedTicks = ticks;
    await _advanceClock(tester);

    expect(popup.seconds, greaterThan(resumedSeconds));
    expect(ticks, greaterThan(resumedTicks));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(events, ['cancel']);
    expect(find.byType(LivingMenuScope), findsNothing);
    expect(popup.running, isFalse);
    expect(background.running, isTrue);

    final disposedSeconds = popup.seconds;
    final disposedTicks = ticks;

    await tester.pump(const Duration(seconds: 2));

    expect(popup.seconds, disposedSeconds);
    expect(ticks, disposedTicks);
    expect(
      () => ChangeNotifier.debugAssertNotDisposed(popup),
      throwsFlutterError,
    );

    await _unmount(tester);
  });

  testWidgets('covering a popup suspends its shared clock and uncovering it '
      'restores the original route and input', (tester) async {
    final events = <String>[];
    await _mount(tester, events);

    final popup = await _open(tester);
    final itemContext = tester.element(find.byKey(_queueKey));
    final route = ModalRoute.of(itemContext)!;

    final dialog = showDialog<void>(
      context: itemContext,
      builder: (context) => AlertDialog(
        title: const Text('Temporary cover'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Return to menu'),
          ),
        ],
      ),
    );

    await tester.pumpAndSettle();

    expect(route.isCurrent, isFalse);
    expect(popup.running, isFalse);
    expect(events, isEmpty);

    await tester.tap(find.text('Return to menu'));
    await tester.pumpAndSettle();
    await dialog;

    expect(route.isCurrent, isTrue);
    expect(popup.running, isTrue);
    expect(LivingStage.of(tester.element(find.byKey(_queueKey))), same(popup));

    final press = await tester.startGesture(
      tester.getCenter(find.byKey(_queueKey)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    final pressed = _queueTransform(tester);
    expect(pressed.transformHitTests, isFalse);
    expect(pressed.transform.entry(0, 0), lessThan(1.0));

    await press.cancel();
    await tester.pumpAndSettle();

    expect(events, isEmpty);
    expect(route.isCurrent, isTrue);
    expect(popup.running, isTrue);
    expect(_queueTransform(tester).transform.entry(0, 0), closeTo(1.0, .002));

    await tester.tap(find.byKey(_queueKey), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    expect(events, ['queue']);
    expect(popup.running, isFalse);
    expect(find.byType(LivingMenuScope), findsNothing);

    await _unmount(tester);
  });

  for (final policy in [
    (
      name: 'appearance reduced tier',
      tier: LivingTier.reduced,
      disableAnimations: false,
      accessibleNavigation: false,
    ),
    (
      name: 'system disableAnimations',
      tier: LivingTier.rich,
      disableAnimations: true,
      accessibleNavigation: false,
    ),
    (
      name: 'system accessibleNavigation',
      tier: LivingTier.rich,
      disableAnimations: false,
      accessibleNavigation: true,
    ),
  ]) {
    testWidgets('${policy.name} suppresses popup motion across lifecycle '
        'changes while preserving touch selection', (tester) async {
      final events = <String>[];

      await _mount(
        tester,
        events,
        tier: policy.tier,
        disableAnimations: policy.disableAnimations,
        accessibleNavigation: policy.accessibleNavigation,
      );

      final popup = await _open(tester);

      expect(popup.tier, LivingTier.reduced);
      expect(popup.running, isFalse);
      expect(_menuSlides(), findsNothing);

      var ticks = 0;
      void countTick() => ticks++;
      popup.addListener(countTick);

      await _advanceClock(tester);
      expect(ticks, 0);
      expect(popup.seconds, 0);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(popup.running, isFalse);
      expect(popup.tier, LivingTier.reduced);
      expect(_menuSlides(), findsNothing);

      final press = await tester.startGesture(
        tester.getCenter(find.byKey(_queueKey)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      final transform = _queueTransform(tester).transform;

      expect(transform.entry(0, 0), 1.0);
      expect(transform.entry(1, 1), 1.0);
      expect(transform.entry(0, 3), 0.0);
      expect(transform.entry(1, 3), 0.0);
      expect(ticks, 0);
      expect(events, isEmpty);

      await press.up();
      await tester.pumpAndSettle();

      expect(events, ['queue']);
      expect(find.byType(LivingMenuScope), findsNothing);
      expect(popup.running, isFalse);
      expect(popup.seconds, 0);
      expect(ticks, 0);

      await _unmount(tester);
    });
  }
}
