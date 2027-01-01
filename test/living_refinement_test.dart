import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/routing/routes.dart';
import 'package:watchto/soul_night/living_stage.dart';
import 'package:watchto/screens/room_screen.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/prism_widgets.dart';
import 'package:watchto/soul_night/themes.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/widgets/chat_panel.dart';
import 'package:watchto/widgets/room_video_surface.dart';

const video = VideoItem(
  id: 'video',
  title: 'Playback test',
  channel: 'Test',
  durationSec: 120,
  posterSeed: 'violet',
  fromYouTube: true,
);

Future<AppState> mount(
  WidgetTester tester,
  UiExperience theme,
  Widget child,
) async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState()..setDisplayName('Maya');
  state.appearance.update(experience: theme);
  addTearDown(state.dispose);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 900);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    AppScope(
      state: state,
      child: MaterialApp(
        builder: (context, body) =>
            AppearanceScope(appearance: state.appearance, child: body!),
        home: Scaffold(body: child),
      ),
    ),
  );
  return state;
}

void main() {
  testWidgets('a new foreground clock does not wait for a sleeping scene', (
    tester,
  ) async {
    final background = LivingClock()
      ..governor.configure(LivingTier.performance);
    final foreground = LivingClock()..governor.configure(LivingTier.ultra);
    addTearDown(background.dispose);
    addTearDown(foreground.dispose);
    background.addListener(() {});
    background.setActive(true);
    await tester.pump();
    final elapsed = background.seconds;
    foreground.addListener(() {});
    foreground.setActive(true);
    await tester.pump(const Duration(microseconds: 8333));
    expect(foreground.seconds, greaterThan(0));
    expect(background.seconds, elapsed);
    foreground.setActive(false);
    background.setActive(false);
    expect(tester.binding.transientCallbackCount, 0);
  });

  for (final cinema in [false, true]) {
    testWidgets('120 Hz drag respects ambient budget cinema=$cinema', (
      tester,
    ) async {
      tester.view.display.refreshRate = 120;
      addTearDown(tester.view.display.resetRefreshRate);
      const target = SizedBox.expand(key: ValueKey('drag-target'));
      await tester.pumpWidget(
        MaterialApp(
          home: LivingStage(
            requested: LivingTier.performance,
            playbackScene: cinema,
            child: target,
          ),
        ),
      );
      final clock = LivingStage.of(tester.element(find.byWidget(target)))!;
      var paints = 0;
      void count() => paints++;
      clock.addListener(count);
      final fast = LivingClock()..governor.configure(LivingTier.ultra);
      var foreground = 0;
      fast.addListener(() => foreground++);
      fast.setActive(true);
      await tester.pump();
      final drag = await tester.startGesture(const Offset(60, 100));
      for (var frame = 0; frame < 24; frame++) {
        await drag.moveBy(const Offset(3, 1));
        await tester.pump(const Duration(microseconds: 8333));
      }
      expect(foreground, 25);
      expect(paints, 7);
      expect(clock.light.dx, lessThan(0));
      expect(clock.pressure, greaterThan(.5));
      await drag.cancel();
      fast.dispose();
      clock.removeListener(count);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
      expect(paints, 7);
    });
  }

  for (final hz in [60, 90, 120]) {
    testWidgets('shared frame delivery and teardown at $hz Hz', (tester) async {
      final clocks = [LivingClock(), LivingClock()];
      var ticks = 0;
      void count() => ticks++;
      for (final clock in clocks) {
        clock.governor.configure(LivingTier.ultra);
        clock.addListener(count);
        clock.setActive(true);
      }
      await tester.pump();
      final start = clocks.first.seconds;
      for (var frame = 0; frame < 12; frame++) {
        await tester.pump(Duration(microseconds: (1e6 / hz).round()));
      }
      expect(ticks, 26);
      expect(clocks.first.seconds - start, closeTo(12 / hz, .00001));
      clocks.first.setActive(false);
      clocks.last.removeListener(count);
      await tester.pump(const Duration(milliseconds: 50));
      expect(ticks, 26);
      for (final clock in clocks) {
        clock.dispose();
      }
    });
  }
  testWidgets('a Prism detail scene cannot paint over its video sibling', (
    tester,
  ) async {
    const root = ValueKey('capture');
    await mount(
      tester,
      UiExperience.prismGlass,
      const RepaintBoundary(
        key: root,
        child: Column(
          children: [
            SizedBox(
              height: 200,
              width: double.infinity,
              child: ColoredBox(color: Color(0xff123456)),
            ),
            Expanded(
              child: PrismScene(
                living: true,
                stationary: true,
                child: SizedBox.expand(),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 80));
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(root),
    );
    final pixel = await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final pixels = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        return pixels!.getUint32(4 * (image.width * 100 + 195));
      } finally {
        image.dispose();
      }
    });
    expect(pixel, 0x123456ff);
    await tester.pumpWidget(const SizedBox());
  });

  for (final theme in [UiExperience.prismGlass, UiExperience.nightscape]) {
    for (final solo in [true, false]) {
      testWidgets(
        '${theme.name} playable entry solo=$solo keeps UI and player inline',
        (tester) async {
          final state = await mount(tester, theme, const SizedBox());
          if (solo) {
            state.watchAlone(video);
          } else {
            state.openRoom(
              MockService().featuredRoom()
                ..video = video
                ..playing = true,
            );
          }
          tester
              .state<NavigatorState>(find.byType(Navigator))
              .push(fadeRoute(const RoomScreen(), stationaryPlayer: true));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 60));
          final surface = find.byType(RoomVideoSurface);
          expect(
            find.ancestor(
              of: find.byType(RoomScreen),
              matching: find.byType(ScaleTransition),
            ),
            findsNothing,
          );
          final inline = tester.getRect(surface);
          await tester.pump(const Duration(milliseconds: 450));
          expect(tester.getRect(surface), inline);
          expect(surface, findsOneWidget);
          expect(tester.getSize(surface).height, inInclusiveRange(190, 225));
          expect(find.byTooltip('Fullscreen').hitTestable(), findsOneWidget);
          if (solo) {
            expect(find.text('Now playing'), findsOneWidget);
          } else {
            expect(find.text('SHARED VIEW'), findsNothing);
            expect(find.text('Barrage on'), findsNothing);
            final chat = tester.getSize(find.byType(ChatPanel));
            expect(chat.height, greaterThan(525));
            expect(find.text('THE CONVERSATION'), findsNothing);
            final playerState = tester.state(surface);
            final initialRevision = state.sourceRevision;
            final rebuilt = <Type>{};
            final previous = debugOnRebuildDirtyWidget;
            debugOnRebuildDirtyWidget = (element, builtOnce) {
              if (builtOnce) rebuilt.add(element.widget.runtimeType);
              previous?.call(element, builtOnce);
            };
            try {
              for (final label in [
                'Voice',
                'People',
                'Chat',
                'Voice',
                'Chat',
              ]) {
                final target = find.widgetWithText(PrismAction, label);
                expect(
                  tester.getSize(target).shortestSide,
                  greaterThanOrEqualTo(48),
                );
                await tester.tap(target);
                await tester.pump(const Duration(milliseconds: 16));
                expect(tester.widget<PrismAction>(target).selected, isTrue);
                expect(tester.state(surface), same(playerState));
                expect(tester.getRect(surface), inline);
              }
            } finally {
              debugOnRebuildDirtyWidget = previous;
            }
            expect(rebuilt, isNot(contains(RoomScreen)));
            expect(rebuilt, isNot(contains(RoomVideoSurface)));
            expect(state.sourceRevision, initialRevision);
          }
          final original = tester.state(surface);
          final revision = state.sourceRevision;
          await tester.tap(find.byTooltip('Fullscreen'));
          await tester.pump();
          expect(tester.state(surface), same(original));
          expect(
            find.byTooltip('Hide flying chat'),
            solo ? findsNothing : findsOneWidget,
          );
          if (!solo) {
            await tester.tap(find.byTooltip('Hide flying chat'));
            await tester.pump();
            expect(find.byTooltip('Show flying chat'), findsOneWidget);
          }
          await tester.tap(find.byTooltip('Exit fullscreen'));
          await tester.pump();
          expect(tester.state(surface), same(original));
          expect(state.sourceRevision, revision);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
    testWidgets(
      '${theme.name} appearance isolates background text and respects contrast',
      (tester) async {
        final state = await mount(tester, theme, const ThemeEntry());
        await tester.tap(find.text('Themes'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        final sheet = find.byType(PrismSheet);
        final blur = find.descendant(
          of: sheet,
          matching: find.byType(BackdropFilter),
        );
        expect(blur, findsOneWidget);
        expect(tester.getSize(blur).height, 144);
        expect(
          tester.getSize(blur).height,
          lessThan(tester.getSize(sheet).height),
        );
        state.appearance.update(prismReadability: true);
        await tester.pump();
        expect(blur, findsNothing);
        expect(sheet, findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
