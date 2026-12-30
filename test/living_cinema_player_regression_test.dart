import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/living_motion.dart';
import 'package:watchto/soul_night/living_stage.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';
import 'package:watchto/widgets/cinema_player.dart';
import 'package:watchto/widgets/share_stage.dart';
import 'package:watchto/widgets/voice_panel.dart';
import 'package:watchto/models/models.dart';

import 'support/windows_prism_fonts.dart';

class _MockSurface extends StatefulWidget {
  const _MockSurface();

  @override
  State<_MockSurface> createState() => _MockSurfaceState();
}

class _MockSurfaceState extends State<_MockSurface> {
  int pointerDowns = 0;
  int disposals = 0;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => pointerDowns++,
      child: const ColoredBox(color: Color(0xff142033)),
    );
  }

  @override
  void dispose() {
    disposals++;
    super.dispose();
  }
}

Finder _button(String label) {
  return find.byWidgetPredicate(
    (widget) => widget is IconButton && widget.tooltip == label,
    description: 'Cinema button $label',
  );
}

Future<void> _activateWithKeyboard(
  WidgetTester tester,
  String label,
  LogicalKeyboardKey key,
) async {
  final button = _button(label);
  expect(button, findsOneWidget);

  final icon = find.descendant(of: button, matching: find.byType(Icon));

  expect(icon, findsWidgets);

  final node = Focus.of(tester.element(icon.first));
  expect(node.canRequestFocus, isTrue);

  node.requestFocus();
  await tester.pump();
  expect(node.hasFocus, isTrue);

  await tester.sendKeyDownEvent(key);
  await tester.pump(const Duration(milliseconds: 40));
  await tester.sendKeyUpEvent(key);
  await tester.pump();
}

void main() {
  windowsPrismTestWidgets(
    'share reactions honor motion, expire and leave chrome accessible',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState()..setDisplayName('Alia');
      addTearDown(state.dispose);
      final room = MockService().featuredRoom()..sharing = 'paused';
      state.openRoom(room);
      state.appearance
        ..update(experience: UiExperience.nightscape)
        ..selectLivingTier(LivingTier.reduced);
      final stage = ShareStage(
        room: room,
        fullscreen: false,
        toggleFullscreen: () {},
      );
      Future<void> display(bool accessible) => tester.pumpWidget(
        AppScope(
          state: state,
          child: AppearanceScope(
            appearance: state.appearance,
            child: MaterialApp(
              home: Scaffold(
                body: MediaQuery(
                  data: MediaQueryData(accessibleNavigation: accessible),
                  child: stage,
                ),
              ),
            ),
          ),
        ),
      );
      await display(false);
      const emoji = '🌠';
      final bubble = find.text(emoji);
      for (final tier in [LivingTier.reduced, LivingTier.rich]) {
        state.appearance.selectLivingTier(tier);
        state.floating.add(emoji);
        await tester.pump();
        await tester.pump();
        final start = tester.getCenter(bubble);
        await tester.pump(const Duration(milliseconds: 800));
        expect(bubble.hitTestable(), findsNothing);
        if (tier == LivingTier.reduced) {
          expect(tester.getCenter(bubble), start);
        } else {
          expect(tester.getCenter(bubble).dy, lessThan(start.dy));
        }
        await tester.pump(const Duration(milliseconds: 1100));
        await tester.pump();
        expect(bubble, findsNothing);
      }
      await tester.pump(const Duration(seconds: 1));
      final chat = _button('Chat');
      expect(chat.hitTestable(), findsNothing);
      await display(true);
      await tester.pump(const Duration(seconds: 5));
      expect(chat.hitTestable(), findsOneWidget);
      await display(false);
      await tester.tap(_button('Voice settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      final slider = find.byType(Slider);
      await tester.scrollUntilVisible(
        slider,
        180,
        scrollable: find.descendant(
          of: find.byType(VoicePanel),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pump(const Duration(milliseconds: 550));
      expect(slider.hitTestable(), findsOneWidget);
      final track = tester.getRect(slider);
      final gesture = await tester.startGesture(track.center);
      await gesture.moveBy(Offset(track.width * .24, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(tester.getRect(slider), track);
      await gesture.up();
      Navigator.of(tester.element(slider)).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await display(true);
      state.floating.add(emoji);
      await tester.pump();
      await tester.pump();
      expect(bubble, findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(state.floating.hasListener, isFalse);
    },
  );

  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadWindowsPrismFonts);
  windowsPrismTestWidgets(
    'Auto suggestion at compact width leaves the three fullscreen actions reachable',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState()..setDisplayName('Mira');
      addTearDown(state.dispose);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(330, 240);
      addTearDown(tester.view.reset);
      final room = MockService().featuredRoom()
        ..video = VideoItem.fromMap({'id': 'test', 'durationSec': 600})
        ..playing = false;
      state.openRoom(room);
      room.quality = '2160p60';
      state.appearance.update(experience: UiExperience.nightscape);
      state.suggestAuto(room, state.sourceRevision);
      expect(state.showAuto, isTrue);
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: AppearanceScope(
            appearance: state.appearance,
            child: MaterialApp(
              home: Scaffold(
                body: CinemaPlayer(
                  room: room,
                  surface: const _MockSurface(),
                  fullscreen: true,
                  barrage: false,
                  onFullscreen: () {},
                  onBarrage: () {},
                ),
              ),
            ),
          ),
        ),
      );
      for (final label in [
        'Show flying chat',
        'Reactions',
        'Exit fullscreen',
      ]) {
        expect(_button(label).hitTestable(), findsOneWidget);
      }
      final keep = find.text('Keep');
      await tester.ensureVisible(keep);
      await tester.pump();
      await tester.tap(keep);
      await tester.pump();
      expect(state.showAuto, isFalse);
      expect(room.quality, '2160p60');
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets(
    'hidden actions reject keyboard focus and accessibility restores them',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState()..setDisplayName('Mira');
      addTearDown(state.dispose);
      final room = MockService().featuredRoom()..playing = true;
      state.openRoom(room);
      state.appearance.update(experience: UiExperience.nightscape);
      var activations = 0;
      final player = CinemaPlayer(
        room: room,
        surface: const _MockSurface(),
        fullscreen: false,
        barrage: false,
        onFullscreen: () => activations++,
        onBarrage: () {},
      );
      Future<void> display(bool accessible) => tester.pumpWidget(
        AppScope(
          state: state,
          child: AppearanceScope(
            appearance: state.appearance,
            child: MaterialApp(
              home: Scaffold(
                body: MediaQuery(
                  data: MediaQueryData(accessibleNavigation: accessible),
                  child: player,
                ),
              ),
            ),
          ),
        ),
      );
      await display(false);
      final slot = _button('Fullscreen');
      final node = Focus.of(
        tester.element(
          find.descendant(of: slot, matching: find.byType(Icon)).first,
        ),
      );
      node.requestFocus();
      await tester.pump();
      expect(node.hasFocus, isTrue);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 400));
      expect(slot.hitTestable(), findsNothing);
      expect(node.canRequestFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(activations, 0);
      await display(true);
      await tester.pump(const Duration(seconds: 3));
      expect(slot.hitTestable(), findsOneWidget);
      expect(node.canRequestFocus, isTrue);
      await tester.tap(slot);
      await tester.pump(const Duration(seconds: 3));
      expect(activations, 1);
      expect(slot.hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final experience in [UiExperience.prismGlass, UiExperience.nightscape]) {
    windowsPrismTestWidgets(
      '${experience.name} preserves CinemaPlayer and surface through interaction',
      (tester) async {
        SharedPreferences.setMockInitialValues({});

        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(960, 540);
        addTearDown(tester.view.reset);

        final state = AppState()..setDisplayName('Meera');
        final room = MockService().featuredRoom();
        state.openRoom(room);
        state.appearance.update(
          experience: experience,
          prismMotion: SoulMotion.balanced,
        );

        final calls = <String>[];
        var fullscreen = false;
        var barrage = false;

        final playerFinder = find.byType(CinemaPlayer, skipOffstage: false);
        final surfaceFinder = find.byType(_MockSurface, skipOffstage: false);

        late LivingClock clock;
        late _MockSurfaceState surfaceState;
        var ticks = 0;

        void recordTick() {
          ticks++;
        }

        try {
          await tester.pumpWidget(
            AppScope(
              state: state,
              child: AppearanceScope(
                appearance: state.appearance,
                child: MaterialApp(
                  theme: AppTheme.light(),
                  home: Scaffold(
                    body: StatefulBuilder(
                      builder: (context, update) {
                        return CinemaPlayer(
                          room: room,
                          surface: const _MockSurface(),
                          fullscreen: fullscreen,
                          barrage: barrage,
                          onFullscreen: () {
                            calls.add('fullscreen');
                            update(() => fullscreen = !fullscreen);
                          },
                          onBarrage: () {
                            calls.add('barrage');
                            update(() => barrage = !barrage);
                          },
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.pump(const Duration(milliseconds: 400));

          expect(playerFinder, findsOneWidget);
          expect(surfaceFinder, findsOneWidget);
          expect(_button('Fullscreen'), findsOneWidget);
          expect(find.byType(LivingControl), findsWidgets);
          expect(find.byType(Slider), findsOneWidget);
          expect(state.solo, isFalse);

          final playerState = tester.state(playerFinder);
          surfaceState = tester.state<_MockSurfaceState>(surfaceFinder);
          final revision = state.sourceRevision;
          final wantsPlay = room.wantsPlay;

          clock = LivingStage.of(tester.element(_button('Fullscreen')))!;

          expect(clock.running, isTrue);
          clock.addListener(recordTick);

          await tester.pump(const Duration(milliseconds: 32));
          expect(ticks, greaterThan(0));

          void verifyIdentity() {
            expect(playerFinder, findsOneWidget);
            expect(surfaceFinder, findsOneWidget);
            expect(tester.state(playerFinder), same(playerState));
            expect(tester.state(surfaceFinder), same(surfaceState));
            expect(surfaceState.mounted, isTrue);
            expect(surfaceState.disposals, 0);
            expect(surfaceState.pointerDowns, 0);
            expect(state.sourceRevision, revision);
            expect(room.wantsPlay, wantsPlay);
            expect(tester.takeException(), isNull);
          }

          verifyIdentity();

          final cancelled = await tester.startGesture(
            tester.getCenter(_button('Fullscreen')),
          );

          await tester.pump();
          await tester.pump(const Duration(milliseconds: 64));

          expect(calls, isEmpty);
          expect(fullscreen, isFalse);

          await cancelled.cancel();
          await tester.pump(const Duration(milliseconds: 180));

          expect(calls, isEmpty);
          expect(fullscreen, isFalse);
          verifyIdentity();

          final background = await tester.startGesture(
            tester.getTopLeft(playerFinder) + const Offset(28, 180),
          );

          await background.cancel();
          await tester.pump();

          expect(calls, isEmpty);
          verifyIdentity();

          await tester.tap(_button('Fullscreen'));
          await tester.pump();

          expect(calls, ['fullscreen']);
          expect(fullscreen, isTrue);
          expect(_button('Exit fullscreen'), findsOneWidget);
          expect(_button('Show flying chat'), findsOneWidget);
          verifyIdentity();

          final cancelledBarrage = await tester.startGesture(
            tester.getCenter(_button('Show flying chat')),
          );

          await tester.pump(const Duration(milliseconds: 50));
          await cancelledBarrage.cancel();
          await tester.pump();

          expect(barrage, isFalse);
          expect(calls, ['fullscreen']);
          verifyIdentity();

          await tester.tap(_button('Show flying chat'));
          await tester.pump();

          expect(barrage, isTrue);
          expect(calls, ['fullscreen', 'barrage']);
          expect(_button('Hide flying chat'), findsOneWidget);
          verifyIdentity();

          for (final size in [
            const Size(330, 220),
            const Size(640, 360),
            const Size(1024, 576),
          ]) {
            tester.view.physicalSize = size;
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 32));

            expect(tester.getSize(playerFinder), size);
            expect(tester.getSize(surfaceFinder), size);
            expect(_button('Exit fullscreen').hitTestable(), findsOneWidget);
            expect(_button('Hide flying chat').hitTestable(), findsOneWidget);
            expect(find.byType(Slider), findsOneWidget);
            verifyIdentity();
          }

          await _activateWithKeyboard(
            tester,
            'Hide flying chat',
            LogicalKeyboardKey.enter,
          );

          expect(barrage, isFalse);
          expect(calls, ['fullscreen', 'barrage', 'barrage']);
          expect(_button('Show flying chat'), findsOneWidget);
          verifyIdentity();

          state.appearance.selectLivingTier(LivingTier.reduced);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 40));

          expect(clock.running, isFalse);

          final reducedTicks = ticks;
          await tester.pump(const Duration(milliseconds: 120));
          expect(ticks, reducedTicks);
          verifyIdentity();

          state.appearance.selectLivingTier(LivingTier.balanced);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 40));

          expect(clock.running, isTrue);
          expect(ticks, greaterThan(reducedTicks));
          verifyIdentity();

          final navigator = Navigator.of(tester.element(playerFinder));

          final covered = navigator.push<void>(
            PageRouteBuilder<void>(
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              pageBuilder: (context, animation, secondaryAnimation) {
                return const Scaffold(
                  body: Center(child: Text('Player covered')),
                );
              },
            ),
          );

          await tester.pump();
          await tester.pump();

          expect(find.text('Player covered'), findsOneWidget);
          expect(clock.running, isFalse);

          final coveredTicks = ticks;
          final coveredSeconds = clock.seconds;

          await tester.pump(const Duration(milliseconds: 240));

          expect(ticks, coveredTicks);
          expect(clock.seconds, coveredSeconds);
          expect(calls, ['fullscreen', 'barrage', 'barrage']);
          verifyIdentity();

          navigator.pop();
          await tester.pump();
          await tester.pump();
          await covered;
          await tester.pump(const Duration(milliseconds: 48));

          expect(find.text('Player covered'), findsNothing);
          expect(clock.running, isTrue);
          expect(ticks, greaterThan(coveredTicks));
          expect(_button('Exit fullscreen'), findsOneWidget);
          verifyIdentity();

          await _activateWithKeyboard(
            tester,
            'Exit fullscreen',
            LogicalKeyboardKey.space,
          );

          expect(fullscreen, isFalse);
          expect(calls, ['fullscreen', 'barrage', 'barrage', 'fullscreen']);
          expect(_button('Fullscreen'), findsOneWidget);
          expect(_button('Show flying chat'), findsNothing);
          verifyIdentity();

          final finalGesture = await tester.startGesture(
            tester.getCenter(_button('Fullscreen')),
          );

          await tester.pump(const Duration(milliseconds: 32));
          await finalGesture.cancel();
          await tester.pump();

          expect(calls.length, 4);
          verifyIdentity();

          await tester.pumpWidget(const SizedBox.shrink());

          expect(playerState.mounted, isFalse);
          expect(surfaceState.mounted, isFalse);
          expect(surfaceState.disposals, 1);
          expect(clock.running, isFalse);

          final disposedTicks = ticks;

          await tester.pump(const Duration(seconds: 3));

          expect(ticks, disposedTicks);
          expect(surfaceState.disposals, 1);
          expect(calls.length, 4);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          state.dispose();
        }
      },
    );
  }
}
