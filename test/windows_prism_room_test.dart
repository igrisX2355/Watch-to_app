import 'support/windows_prism_fonts.dart';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/screens/room_screen.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/prism_widgets.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';
import 'package:watchto/widgets/chat_panel.dart';
import 'package:watchto/widgets/room_video_surface.dart';
import 'package:watchto/widgets/room_settings_sheet.dart';
import 'package:watchto/widgets/voice_panel.dart';
import 'package:watchto/widgets/social_sheet.dart';
import 'package:watchto/soul_night/prism_presence.dart';

Future<AppState> roomHarness(
  WidgetTester tester, {
  double width = 390,
  double height = 900,
  double scale = 1,
  bool still = false,
  UiExperience experience = UiExperience.prismGlass,
}) async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState()..setDisplayName('Meera');
  state.openRoom(MockService().featuredRoom());
  state.appearance.update(
    experience: experience,
    prismMotion: still ? SoulMotion.reduced : SoulMotion.balanced,
  );
  addTearDown(state.dispose);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    RepaintBoundary(
      key: const ValueKey('room-capture'),
      child: AppScope(
        state: state,
        child: AppearanceScope(
          appearance: state.appearance,
          child: MaterialApp(
            theme: experience == UiExperience.soulNight
                ? AppTheme.soulNight()
                : AppTheme.light(),
            home: const RoomScreen(),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(seconds: 2));
  await tester.pump();
  return state;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadWindowsPrismFonts);
  Future<void> selectTab(WidgetTester tester, String label) async {
    final action = find.descendant(
      of: find.byType(PrismAction),
      matching: find.text(label),
    );
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pumpAndSettle();
  }

  windowsPrismTestWidgets(
    'Prism search and friends retain real catalog and unavailable service feedback',
    (tester) async {
      await roomHarness(tester, still: true);
      await tester.tap(find.byTooltip('Search & play in this room'));
      await tester.pumpAndSettle();
      expect(find.byType(PrismPane).evaluate().length, greaterThanOrEqualTo(2));
      expect(find.byType(TextField), findsWidgets);
      expect(find.byTooltip('Close'), findsOneWidget);
      expect(find.text('Search videos'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Search videos'), findsNothing);
      expect(find.byTooltip('Close'), findsNothing);
      await tester.tap(find.byTooltip('Search & play in this room'));
      await tester.pumpAndSettle();
      expect(find.text('Search videos'), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Search videos'), findsNothing);
      expect(find.byTooltip('Close'), findsNothing);
      showFriends(tester.element(find.byType(RoomScreen)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(PrismPane).evaluate().length, greaterThanOrEqualTo(2));
      expect(find.text('Friends'), findsOneWidget);
      expect(
        find.text('Could not update friends. Check code or connection.'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Friends'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets(
    'Prism reaction packs reflow at large text without losing draft',
    (tester) async {
      final state = await roomHarness(
        tester,
        width: 320,
        scale: 2,
        still: true,
      );
      await tester.enterText(find.byType(TextField), 'Keep this thought');
      final revision = state.sourceRevision;
      await tester.tap(find.byTooltip('Reactions'));
      await tester.pumpAndSettle();
      final diffusion = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(PrismSheet),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is DecoratedBox &&
                    widget.decoration is BoxDecoration &&
                    (widget.decoration as BoxDecoration).gradient
                        is LinearGradient,
              ),
            )
            .first,
      );
      final gradient = (diffusion.decoration as BoxDecoration).gradient!;
      expect(
        gradient.colors.every((color) => color == color.withValues(alpha: 1)),
        isTrue,
      );
      for (final pack in ['Cinema', 'Desi', 'Afterglow', 'Chaos', 'Stickers']) {
        await tester.ensureVisible(find.text(pack));
        await tester.pumpAndSettle();
        await tester.tap(find.text(pack));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Keep this thought',
      );
      expect(state.sourceRevision, revision);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets(
    'Prism message keyboard action and theatre preserve real state',
    (tester) async {
      final state = await roomHarness(tester, width: 1440, still: true);
      state.sendMessage('Keyboard conversation');
      await tester.pumpAndSettle();
      final message = find.text('Keyboard conversation');
      final messageFocus = Focus.of(tester.element(message));
      messageFocus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(PrismSheet), findsOneWidget);
      await tester.tap(find.text('Reply'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Unsent reply');
      final chat = tester.state(find.byType(ChatPanel));
      final player = tester.state(find.byType(RoomVideoSurface));
      final revision = state.sourceRevision;
      await tester.tap(find.byTooltip('Theatre'));
      await tester.pumpAndSettle();
      expect(find.byType(ChatPanel).hitTestable(), findsNothing);
      expect(tester.state(find.byType(RoomVideoSurface)), same(player));
      await tester.tap(find.byTooltip('Theatre'));
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(ChatPanel)), same(chat));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Unsent reply',
      );
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(
        state.activeRoom!.messages.last.replyTo!.text,
        'Keyboard conversation',
      );
      expect(state.sourceRevision, revision);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets(
    'Prism replies, sticker sends and target reactions use real callbacks',
    (tester) async {
      final state = await roomHarness(tester, still: true);
      final room = state.activeRoom!;
      room.messages.clear();
      state.sendMessage('A shared detail');
      await tester.pump();
      await tester.longPress(find.text('A shared detail'));
      await tester.pumpAndSettle();
      expect(find.byType(PrismSheet), findsOneWidget);
      await tester.tap(find.text('Reply'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Cancel reply'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Reply kept');
      await selectTab(tester, 'People');
      await selectTab(tester, 'Chat');
      expect(find.byTooltip('Cancel reply'), findsOneWidget);
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      expect(room.messages.last.replyTo?.text, 'A shared detail');
      final target = room.messages.last;
      await tester.longPress(find.text('Reply kept'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('React to message'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('LOL'));
      await tester.pumpAndSettle();
      expect(target.reactions['😂'], contains(state.self!.id));
      await tester.tap(find.byTooltip('Reactions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Love it'));
      await tester.pump();
      expect(room.messages.last.text, '😍');
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets(
    'Prism voice, presence and barrage read actual live state',
    (tester) async {
      final state = await roomHarness(tester, width: 1024, still: true);
      final room = state.activeRoom!;
      await selectTab(tester, 'Voice');
      final before = state.self!.voiceState;
      final control = find.descendant(
        of: find.byType(VoicePanel),
        matching: find.text(before == VoiceState.live ? 'Mute' : 'Unmute'),
      );
      await tester.tap(control);
      await tester.pumpAndSettle();
      expect(state.self!.voiceState, isNot(before));
      await tester.tap(find.byTooltip('Deafen'));
      await tester.pumpAndSettle();
      expect(state.self!.voiceState, VoiceState.deafened);
      expect(find.byTooltip('Undeafen'), findsOneWidget);
      final sliderFinder = find.descendant(
        of: find.byType(VoicePanel),
        matching: find.byType(Slider),
      );
      await tester.scrollUntilVisible(
        sliderFinder,
        200,
        scrollable: find.descendant(
          of: find.byType(VoicePanel),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      final slider = tester.widget<Slider>(sliderFinder);
      slider.onChanged!(.4);
      await tester.pump();
      expect(tester.widget<Slider>(sliderFinder).value, .4);
      room.participants.first.speaking = true;
      room.participants.first.voiceState = VoiceState.live;
      state.setConnection(ConnectionStatus.reconnecting);
      tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(VoicePanel),
              matching: find.byType(Scrollable),
            ),
          )
          .position
          .jumpTo(0);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Reconnecting…'), findsOneWidget);
      expect(
        tester
            .widgetList<PrismPresence>(find.byType(PrismPresence))
            .any((presence) => presence.speaking),
        isTrue,
      );
      state.setConnection(ConnectionStatus.connected);
      await tester.pumpAndSettle();
      expect(find.text('Barrage on'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('Barrage off'), findsNothing);
      expect(find.byTooltip('Hide flying chat'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets(
    'Prism queue, room information and invite code keep existing state',
    (tester) async {
      final state = await roomHarness(tester, still: true);
      final room = state.activeRoom!;
      state.enqueueVideo(MockService().trending().first);
      final queued = room.queue.length;
      await selectTab(tester, 'Queue');
      expect(find.byType(PrismSheet), findsOneWidget);
      expect(find.text('Up next'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(room.queue.length, queued);
      final context = tester.element(find.byType(RoomScreen));
      showRoomSettings(context, room);
      await tester.pumpAndSettle();
      expect(find.byType(PrismSheet), findsOneWidget);
      final code = room.code;
      expect(find.text(code), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets(
    'Prism keyboard, large text, reduced motion and lifecycle',
    (tester) async {
      await roomHarness(tester, width: 320, height: 700, scale: 2, still: true);
      final semantics = tester.ensureSemantics();
      expect(find.text('Barrage on'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('Barrage off'), findsNothing);
      expect(find.byTooltip('Hide flying chat'), findsNothing);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Search & play'));
      await tester.pumpAndSettle();
      expect(find.text('Search videos'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await selectTab(tester, 'Chat');
      await tester.tap(find.byType(TextField));
      tester.view.viewInsets = const FakeViewPadding(bottom: 310);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Send').hitTestable(), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final focus = tester.widget<TextButton>(
        find
            .descendant(
              of: find.byType(PrismAction),
              matching: find.byType(TextButton),
            )
            .first,
      );
      expect(
        focus.style!.minimumSize!.resolve({})!.height,
        greaterThanOrEqualTo(48),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.takeException(), isNull);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets(
    'Prism rich social tickers suspend while hidden and backgrounded',
    (tester) async {
      final state = await roomHarness(tester, width: 1024);
      state.appearance.update(prismMotion: SoulMotion.full);
      await selectTab(tester, 'Voice');
      await selectTab(tester, 'Chat');
      final voice = tester.element(
        find.byType(VoicePanel, skipOffstage: false),
      );
      expect(TickerMode.valuesOf(voice).enabled, isFalse);
      final chat = tester.element(find.byType(ChatPanel));
      expect(TickerMode.valuesOf(chat).enabled, isTrue);
      await tester.tap(find.byTooltip('Reactions'));
      await tester.pumpAndSettle();
      for (final pack in ['Cinema', 'Desi', 'Chaos', 'Stickers']) {
        await tester.tap(find.text(pack));
        await tester.pump(const Duration(milliseconds: 16));
      }
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(
        TickerMode.valuesOf(tester.element(find.text('Cinema'))).enabled,
        isFalse,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      expect(TickerMode.valuesOf(chat).enabled, isFalse);
      expect(tester.binding.framesEnabled, isFalse);
      expect(tester.binding.transientCallbackCount, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(TickerMode.valuesOf(chat).enabled, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  for (final experience in [UiExperience.classic, UiExperience.soulNight]) {
    windowsPrismTestWidgets(
      'legacy ${experience.name} room has no Prism surfaces',
      (tester) async {
        final state = await roomHarness(tester, experience: experience);
        expect(find.byType(PrismScene), findsNothing);
        expect(find.byType(PrismPane), findsNothing);
        expect(find.byType(PrismPresence), findsNothing);
        expect(state.appearance.experience, experience);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  windowsPrismTestWidgets(
    'optional Prism room uses the real preserved player and messages',
    (tester) async {
      final state = await roomHarness(tester);
      final room = state.activeRoom!;
      final revision = state.sourceRevision;
      expect(find.byType(PrismScene), findsOneWidget);
      expect(find.byType(RoomVideoSurface), findsOneWidget);
      expect(find.text('SHARED VIEW'), findsNothing);
      await tester.enterText(find.byType(TextField), 'A prism moment');
      await tester.tap(find.byTooltip('Send'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(room.messages.last.text, 'A prism moment');
      expect(state.sourceRevision, revision);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets(
    'Prism tabs preserve draft, reply, focus and chat scroll identity',
    (tester) async {
      final state = await roomHarness(tester);
      state.activeRoom!.messages.addAll(
        List.generate(
          30,
          (index) => ChatMessage(
            id: 'history-$index',
            authorId: 'guest',
            authorName: 'Guest',
            avatarSeed: 'ice',
            text: 'History line $index',
            time: DateTime(2026, 12, 30, 12, index),
          ),
        ),
      );
      state.setConnection(ConnectionStatus.connected);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Keep my draft');
      final chatState = tester.state(find.byType(ChatPanel));
      final field = tester.widget<TextField>(find.byType(TextField));
      final focus = field.focusNode;
      final list = tester.widget<ListView>(
        find.descendant(
          of: find.byType(ChatPanel),
          matching: find.byType(ListView),
        ),
      );
      list.controller!.jumpTo(160);
      await tester.pumpAndSettle();
      expect(focus!.hasFocus, isTrue);
      await tester.tap(find.text('People').hitTestable());
      await tester.pumpAndSettle();
      expect(find.byType(TextField).hitTestable(), findsNothing);
      await tester.tap(find.text('Chat').hitTestable());
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(ChatPanel)), same(chatState));
      expect(
        tester.widget<TextField>(find.byType(TextField)).focusNode,
        same(focus),
      );
      expect(field.controller!.text, 'Keep my draft');
      expect(list.controller!.offset, 160);
      expect(focus.hasFocus, isTrue);
      focus.unfocus();
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isFalse);
      await tester.tap(find.text('People').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chat').hitTestable());
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets(
    'Prism repeated compact and effects round trips retain live chat',
    (tester) async {
      final state = await roomHarness(tester);
      state.activeRoom!.playing = false;
      state.activeRoom!.messages.addAll(
        List.generate(
          40,
          (index) => ChatMessage(
            id: 'round-trip-$index',
            authorId: 'guest',
            authorName: 'Guest',
            avatarSeed: 'ice',
            text: 'Retained history $index',
            time: DateTime(2026, 12, 30, 12, index),
          ),
        ),
      );
      state.setConnection(ConnectionStatus.connected);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'An ongoing conversation');
      final field = tester.widget<TextField>(find.byType(TextField));
      final selection = const TextSelection(baseOffset: 3, extentOffset: 10);
      field.controller!.selection = selection;
      final chat = tester.state(find.byType(ChatPanel));
      final player = tester.state(find.byType(RoomVideoSurface));
      final scroll = tester
          .widget<ListView>(
            find.descendant(
              of: find.byType(ChatPanel),
              matching: find.byType(ListView),
            ),
          )
          .controller!;
      scroll.jumpTo(160);
      await tester.pumpAndSettle();
      final revision = state.sourceRevision;
      for (var cycle = 0; cycle < 2; cycle++) {
        for (final compact in [true, false]) {
          tester.platformDispatcher.textScaleFactorTestValue = compact ? 2 : 1;
          tester.view.viewInsets = FakeViewPadding(bottom: compact ? 300 : 0);
          state.appearance.update(
            prismMotion: compact ? SoulMotion.reduced : SoulMotion.full,
            prismReadability: compact,
          );
          await tester.pumpAndSettle();
          final current = tester.widget<TextField>(find.byType(TextField));
          expect(tester.state(find.byType(ChatPanel)), same(chat));
          expect(tester.state(find.byType(RoomVideoSurface)), same(player));
          expect(current.controller, same(field.controller));
          expect(current.focusNode, same(field.focusNode));
          expect(current.focusNode!.hasFocus, isTrue);
          expect(current.controller!.text, 'An ongoing conversation');
          expect(current.controller!.selection, selection);
          expect(scroll.offset, 160);
          expect(state.sourceRevision, revision);
          expect(
            find.byType(BackdropFilter).evaluate().length,
            compact ? 0 : 1,
          );
          expect(tester.takeException(), isNull);
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final width in [320.0, 390.0, 768.0, 1024.0, 1440.0]) {
    for (final scale in [1.0, 2.0]) {
      windowsPrismTestWidgets('Prism room layout $width at $scale text', (
        tester,
      ) async {
        await roomHarness(tester, width: width, scale: scale, still: true);
        for (final label in ['People', 'Voice', 'Chat']) {
          final action = find.descendant(
            of: find.byType(PrismAction),
            matching: find.text(label),
          );
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          await tester.tap(action);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        expect(find.byType(RoomVideoSurface), findsOneWidget);
        expect(
          find.byType(BackdropFilter).evaluate().length,
          lessThanOrEqualTo(2),
        );
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }

  windowsPrismTestWidgets('optional local room raster captures', (
    tester,
  ) async {
    final font = File('/system/fonts/Roboto-Regular.ttf');
    if (font.existsSync()) {
      await (FontLoader('Roboto')..addFont(
            Future.value(ByteData.sublistView(font.readAsBytesSync())),
          ))
          .load();
    }
    final state = await roomHarness(tester);
    Future<void> capture(String name) async {
      await tester.pumpAndSettle();
      await expectLater(
        find.byKey(const ValueKey('room-capture')),
        matchesGoldenFile('../build/task-14/$name.png'),
      );
    }

    state.sendMessage('That light through the window.');
    await capture('room-phone');
    for (final width in [768.0, 1024.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 1000);
      await capture('room-${width.toInt()}');
    }
    await selectTab(tester, 'People');
    await capture('room-people');
    await selectTab(tester, 'Voice');
    await capture('room-voice');
    await selectTab(tester, 'Chat');
    tester.view.physicalSize = const Size(390, 900);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Reactions'));
    await capture('room-reactions');
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search & play in this room'));
    await capture('room-search');
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !const bool.fromEnvironment('PRISM_CAPTURE'));
}
