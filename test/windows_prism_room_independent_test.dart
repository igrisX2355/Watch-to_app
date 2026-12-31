import 'support/windows_prism_fonts.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/screens/room_screen.dart';
import 'package:watchto/services/framework_client.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/prism_cinema.dart';
import 'package:watchto/soul_night/prism_social_activity.dart';
import 'package:watchto/soul_night/prism_widgets.dart';
import 'package:watchto/soul_night/v2_tokens.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';
import 'package:watchto/widgets/chat_panel.dart';
import 'package:watchto/widgets/room_settings_sheet.dart';
import 'package:watchto/widgets/room_video_surface.dart';
import 'package:watchto/widgets/social_sheet.dart';

import 'reaction_delivery_test.dart' show ReactionApi, ReactionState;

class _LoadingFriendsState extends AppState {
  final pending = Completer<void>();

  @override
  Future<void> refreshNotifications() => pending.future;
}

Future<AppState> independentRoom(
  WidgetTester tester, {
  AppState? supplied,
  double width = 390,
  double scale = 1,
  SoulMotion motion = SoulMotion.reduced,
  bool chatOnly = false,
  Room? suppliedRoom,
}) async {
  SharedPreferences.setMockInitialValues({});
  final state = supplied ?? AppState();
  state.setDisplayName('Meera');
  final room = suppliedRoom ?? MockService().featuredRoom();
  room.playing = false;
  room.hostId = 'you';
  state.openRoom(room);
  state.appearance.update(
    experience: UiExperience.prismGlass,
    prismMotion: motion,
  );
  addTearDown(state.dispose);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 900);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    AppScope(
      state: state,
      child: AppearanceScope(
        appearance: state.appearance,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: chatOnly
              ? Scaffold(body: ChatPanel(room: room))
              : const RoomScreen(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return state;
}

Future<void> independentTab(WidgetTester tester, String name) async {
  final target = find.descendant(
    of: find.byType(PrismAction),
    matching: find.text(name),
  );
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadWindowsPrismFonts);
  windowsPrismTestWidgets(
    'independent resize retains reply draft focus scroll and player',
    (tester) async {
      final state = await independentRoom(tester);
      final room = state.activeRoom!;
      room.messages.clear();
      room.messages.addAll(
        List.generate(
          50,
          (index) => ChatMessage(
            id: 'independent-$index',
            authorId: 'guest',
            authorName: 'Guest',
            avatarSeed: 'ice',
            text: 'Independent history $index',
            time: DateTime(2026, 12, 30, 12, index),
          ),
        ),
      );
      state.setConnection(ConnectionStatus.connected);
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Independent history 49'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reply'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Resize must keep this');
      final chat = tester.state(find.byType(ChatPanel));
      final player = tester.state(find.byType(RoomVideoSurface));
      final field = tester.widget<TextField>(find.byType(TextField));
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
      for (final width in [768.0, 1024.0, 1440.0, 390.0]) {
        tester.view.physicalSize = Size(width, 900);
        await tester.pumpAndSettle();
        expect(tester.state(find.byType(ChatPanel)), same(chat));
        expect(tester.state(find.byType(RoomVideoSurface)), same(player));
        expect(field.controller!.text, 'Resize must keep this');
        expect(field.focusNode!.hasFocus, isTrue);
        expect(scroll.offset, 160);
        expect(find.byTooltip('Cancel reply'), findsOneWidget);
        await independentTab(tester, 'Voice');
        await independentTab(tester, 'Chat');
        expect(field.focusNode!.hasFocus, isTrue);
        expect(scroll.offset, 160);
        expect(tester.takeException(), isNull);
      }
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      final currentField = tester.widget<TextField>(find.byType(TextField));
      final currentScroll = tester
          .widget<ListView>(
            find.descendant(
              of: find.byType(ChatPanel),
              matching: find.byType(ListView),
            ),
          )
          .controller!;
      expect(
        {
          'chat state retained': identical(
            tester.state(find.byType(ChatPanel)),
            chat,
          ),
          'player state retained': identical(
            tester.state(find.byType(RoomVideoSurface)),
            player,
          ),
          'draft retained':
              currentField.controller!.text == 'Resize must keep this',
          'focus retained': currentField.focusNode!.hasFocus,
          'scroll retained': currentScroll.offset == 160,
        },
        {
          'chat state retained': true,
          'player state retained': true,
          'draft retained': true,
          'focus retained': true,
          'scroll retained': true,
        },
      );
      expect(tester.state(find.byType(ChatPanel)), same(chat));
      expect(tester.state(find.byType(RoomVideoSurface)), same(player));
      expect(field.focusNode!.hasFocus, isTrue);
      expect(field.controller!.text, 'Resize must keep this');
      expect(scroll.offset, 160);
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();
      tester.platformDispatcher.textScaleFactorTestValue = 1;
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      expect(room.messages.last.text, 'Resize must keep this');
      expect(room.messages.last.replyTo!.id, 'independent-49');
      expect(state.sourceRevision, revision);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets(
    'independent IME alone retains the actual player and chat state',
    (tester) async {
      final state = await independentRoom(tester);
      await tester.enterText(find.byType(TextField), 'Keyboard boundary draft');
      final chat = tester.state(find.byType(ChatPanel));
      final player = tester.state(find.byType(RoomVideoSurface));
      final revision = state.sourceRevision;
      tester.view.viewInsets = const FakeViewPadding(bottom: 310);
      await tester.pumpAndSettle();
      expect(
        {
          'chat state retained': identical(
            tester.state(find.byType(ChatPanel)),
            chat,
          ),
          'player state retained': identical(
            tester.state(find.byType(RoomVideoSurface)),
            player,
          ),
          'focus retained': tester
              .widget<TextField>(find.byType(TextField))
              .focusNode!
              .hasFocus,
          'draft retained':
              tester
                  .widget<TextField>(find.byType(TextField))
                  .controller!
                  .text ==
              'Keyboard boundary draft',
          'source revision retained': state.sourceRevision == revision,
        },
        {
          'chat state retained': true,
          'player state retained': true,
          'focus retained': true,
          'draft retained': true,
          'source revision retained': true,
        },
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final width in [320.0, 390.0, 768.0, 1024.0, 1440.0]) {
    for (final scale in [1.0, 2.0]) {
      windowsPrismTestWidgets(
        'independent sheets $width text $scale keep queue semantics',
        (tester) async {
          final state = await independentRoom(
            tester,
            width: width,
            scale: scale,
          );
          final room = state.activeRoom!;
          room.queue.clear();
          final revision = state.sourceRevision;
          await independentTab(tester, 'Queue');
          expect(find.text('Queue is empty.'), findsOneWidget);
          expect(find.byType(PrismRoomSheet), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.byTooltip('Close'));
          await tester.pumpAndSettle();
          final video = MockService().trending()[1];
          expect(state.enqueueVideo(video), isTrue);
          await tester.pumpAndSettle();
          await independentTab(tester, 'Queue');
          expect(
            find.descendant(
              of: find.byType(PrismRoomSheet),
              matching: find.text(video.title),
            ),
            findsOneWidget,
          );
          await tester.tap(find.byTooltip('Remove from queue'));
          await tester.pumpAndSettle();
          expect(room.queue, isEmpty);
          expect(find.text('Queue is empty.'), findsOneWidget);
          expect(state.sourceRevision, revision);
          expect(tester.takeException(), isNull);
          await tester.tap(find.byTooltip('Close'));
          await tester.pumpAndSettle();
          showRoomSettings(tester.element(find.byType(RoomScreen)), room);
          await tester.pumpAndSettle();
          expect(find.byType(PrismRoomSheet), findsOneWidget);
          expect(find.byTooltip('Close').hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.byTooltip('Close'));
          await tester.pumpAndSettle();
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }

  windowsPrismTestWidgets(
    'independent reaction UI sends exact remote IDs and rolls back',
    (tester) async {
      final api = ReactionApi();
      final state = ReactionState(api);
      await independentRoom(tester, supplied: state, chatOnly: true);
      final room = state.activeRoom!;
      final target = ChatMessage(
        id: 'b7ae9874-3d91-4e08-8cfe-1fe05ad883c7',
        authorId: 'guest',
        authorName: 'Guest',
        avatarSeed: 'ice',
        text: 'Remote reaction target',
        time: DateTime(2026),
      );
      room.messages
        ..clear()
        ..add(target);
      state.online = true;
      state.setConnection(ConnectionStatus.connected);
      await tester.pumpAndSettle();
      final revision = state.sourceRevision;
      await tester.longPress(find.text(target.text));
      await tester.pumpAndSettle();
      await tester.tap(find.text('React to message'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('LOL'));
      await tester.pumpAndSettle();
      expect(api.requests, hasLength(1));
      expect(api.requests.single.message, target.id);
      expect(api.requests.single.emoji, '😂');
      expect(api.requests.single.active, isTrue);
      expect(target.reactions['😂'], contains('you'));
      api.requests.single.done.complete();
      await tester.pumpAndSettle();
      final capsule = find.descendant(
        of: find.byType(ChatPanel),
        matching: find.byType(TextButton),
      );
      expect(capsule, findsOneWidget);
      await tester.tap(capsule);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(target.reactions['😂'], isNull);
      expect(api.requests, hasLength(2));
      expect(api.requests.last.message, target.id);
      expect(api.requests.last.active, isFalse);
      api.requests.last.done.completeError(const ApiException(503, 'busy'));
      await tester.pumpAndSettle();
      expect(target.reactions['😂'], contains('you'));
      expect(state.reactionFailed, isTrue);
      expect(
        find.text('Could not sync reaction. Change undone.'),
        findsOneWidget,
      );
      expect(state.sourceRevision, revision);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets(
    'independent friends late loading completion is safe after close',
    (tester) async {
      final state = _LoadingFriendsState();
      await independentRoom(tester, supplied: state);
      showFriends(tester.element(find.byType(RoomScreen)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.byTooltip('Send request'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (widget) =>
                    widget is IconButton && widget.tooltip == 'Send request',
              ),
            )
            .onPressed,
        isNull,
      );
      expect(
        find.text('Could not update friends. Check code or connection.'),
        findsNothing,
      );
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      state.pending.complete();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 31));
      expect(find.text('Friends'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets(
    'independent remote invite copies full code and link at 200 percent',
    (tester) async {
      final api = ReactionApi();
      final state = ReactionState(api);
      final featured = MockService().featuredRoom();
      final room = Room(
        id: featured.id,
        code: '1a2b3c4d5e6f7890',
        name: featured.name,
        hostId: 'you',
        video: featured.video,
        participants: featured.participants,
      );
      await independentRoom(
        tester,
        supplied: state,
        suppliedRoom: room,
        width: 320,
        scale: 2,
      );
      state.online = true;
      state.setConnection(ConnectionStatus.connected);
      await tester.pumpAndSettle();
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add(call.arguments['text'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final revision = state.sourceRevision;
      for (final label in ['Copy room code', 'Copy room link']) {
        await tester.tap(find.byTooltip('Invite'));
        await tester.pumpAndSettle();
        expect(find.byType(PrismRoomSheet), findsOneWidget);
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(find.byType(PrismRoomSheet), findsNothing);
        expect(tester.takeException(), isNull);
      }
      final code = room.code.toUpperCase();
      expect(copied, [code, 'https://watchto.app/r/$code']);
      expect(state.sourceRevision, revision);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets(
    'independent empty chat and ended room have truthful states',
    (tester) async {
      final state = await independentRoom(tester);
      state.activeRoom!.messages.clear();
      state.setConnection(ConnectionStatus.connected);
      await tester.pumpAndSettle();
      expect(find.text('Say hi 👋'), findsOneWidget);
      final count = state.activeRoom!.messages.length;
      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(state.activeRoom!.messages, hasLength(count));
      state.leaveRoom();
      await tester.pumpAndSettle();
      expect(find.text('Room ended'), findsOneWidget);
      expect(find.byType(RoomVideoSurface), findsNothing);
      expect(find.byType(PrismCinema), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final change in ['motion', 'readability', 'device accessibility']) {
    windowsPrismTestWidgets(
      'independent $change change preserves active chat state',
      (tester) async {
        final state = await independentRoom(tester, motion: SoulMotion.full);
        await tester.enterText(find.byType(TextField), 'An accessible draft');
        final chat = tester.state(find.byType(ChatPanel));
        final player = tester.state(find.byType(RoomVideoSurface));
        final revision = state.sourceRevision;
        expect(find.byType(BackdropFilter), findsOneWidget);
        if (change == 'motion') {
          state.appearance.update(prismMotion: SoulMotion.reduced);
        } else if (change == 'readability') {
          state.appearance.update(prismReadability: true);
        } else {
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(
                disableAnimations: true,
                highContrast: true,
              );
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
        }
        await tester.pumpAndSettle();
        expect(find.byType(BackdropFilter), findsNothing);
        final field = tester.widget<TextField>(find.byType(TextField));
        expect(
          {
            'chat state retained': identical(
              tester.state(find.byType(ChatPanel)),
              chat,
            ),
            'player state retained': identical(
              tester.state(find.byType(RoomVideoSurface)),
              player,
            ),
            'focus retained': field.focusNode!.hasFocus,
            'draft retained': field.controller!.text == 'An accessible draft',
            'source revision retained': state.sourceRevision == revision,
          },
          {
            'chat state retained': true,
            'player state retained': true,
            'focus retained': true,
            'draft retained': true,
            'source revision retained': true,
          },
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final motion in SoulMotion.values) {
    windowsPrismTestWidgets(
      'independent ${motion.name} room effects obey bounded policy',
      (tester) async {
        final state = await independentRoom(tester, motion: motion);
        final effects = PrismEffects.of(
          tester.element(find.byType(PrismCinema)),
        );
        expect(effects.blurSigma, switch (motion) {
          SoulMotion.reduced => 0,
          SoulMotion.balanced => 8,
          SoulMotion.full => 12,
        });
        expect(effects.maxDecorativeLayers, 5);
        expect(
          effects.maxConcurrentControllers,
          motion == SoulMotion.reduced ? 0 : 1,
        );
        expect(PrismTokens.press, const Duration(milliseconds: 120));
        expect(PrismTokens.transition, const Duration(milliseconds: 240));
        final filters = find.byType(BackdropFilter).evaluate().length;
        expect(filters, motion == SoulMotion.reduced ? 0 : 1);
        await tester.tap(find.byTooltip('Reactions'));
        await tester.pumpAndSettle();
        expect(find.byType(BackdropFilter).evaluate().length, filters);
        expect(tester.binding.transientCallbackCount, 0);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        state.appearance.update(prismReadability: true);
        await tester.pumpAndSettle();
        expect(find.byType(BackdropFilter), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(tester.binding.transientCallbackCount, 0);
        expect(tester.takeException(), isNull);
      },
    );
  }

  windowsPrismTestWidgets(
    'independent keyboard activation target sizes and covered route',
    (tester) async {
      await independentRoom(tester, width: 1024, motion: SoulMotion.full);
      expect(find.text('SHARED VIEW'), findsNothing);
      expect(find.text('Barrage on'), findsNothing);
      for (final label in ['Chat', 'People', 'Voice', 'Queue']) {
        final target = find.descendant(
          of: find.byType(PrismAction),
          matching: find.text(label),
        );
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        final action = find.ancestor(
          of: target,
          matching: find.byType(PrismAction),
        );
        final bounds = tester.getSize(action);
        expect(bounds.width, greaterThanOrEqualTo(48));
        expect(bounds.height, greaterThanOrEqualTo(48));
      }
      final queue = find.descendant(
        of: find.byType(PrismAction),
        matching: find.text('Queue'),
      );
      Focus.of(tester.element(queue)).requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(find.byType(PrismRoomSheet), findsOneWidget);
      final room = tester.element(
        find.byType(PrismCinema, skipOffstage: false),
      );
      final chat = tester.element(find.byType(ChatPanel, skipOffstage: false));
      expect(ModalRoute.of(room)!.isCurrent, isFalse);
      expect(TickerMode.valuesOf(chat).enabled, isFalse);
      expect(
        tester.getSize(find.byTooltip('Close')).shortestSide,
        greaterThanOrEqualTo(48),
      );
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(TickerMode.valuesOf(chat).enabled, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
