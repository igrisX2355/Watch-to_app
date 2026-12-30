import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/widgets/chat_panel.dart';
import 'package:watchto/widgets/room_video_surface.dart';
import 'package:watchto/widgets/voice_panel.dart';

import 'reaction_delivery_test.dart' show ReactionApi, ReactionState;
import 'support/windows_prism_fonts.dart';
import 'windows_prism_room_independent_test.dart'
    show independentRoom, independentTab;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadWindowsPrismFonts);

  windowsPrismTestWidgets(
    'owner R1 repeated Theatre crossings restore the live IME draft on resize',
    (tester) async {
      final state = await independentRoom(tester, width: 1440);
      final room = state.activeRoom!;
      final count = room.messages.length;
      final player = tester.state(find.byType(RoomVideoSurface));
      final revision = state.sourceRevision;
      await tester.tap(find.byTooltip('Theatre'));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(390, 900);
      await tester.pumpAndSettle();
      final chat = tester.state(find.byType(ChatPanel));
      final field = tester.widget<TextField>(find.byType(TextField));
      final draft = tester.widget<ChatPanel>(find.byType(ChatPanel)).draft!;
      draft.reply = room.messages.first;
      await tester.showKeyboard(find.byType(TextField));
      for (final width in [900.0, 1024.0, 1440.0]) {
        final editing = TextEditingValue(
          text: 'Reply नमस्ते $width',
          selection: const TextSelection.collapsed(offset: 10),
          composing: const TextRange(start: 6, end: 12),
        );
        tester.testTextInput.updateEditingValue(editing);
        await tester.pump();
        expect(field.controller!.value, editing);
        tester.view.physicalSize = Size(width, 900);
        await tester.pumpAndSettle();
        expect(field.focusNode!.canRequestFocus, isFalse);
        expect(field.focusNode!.hasFocus, isFalse);
        expect(find.byType(ChatPanel).hitTestable(), findsNothing);
        field.onSubmitted!(editing.text);
        state.setConnection(ConnectionStatus.reconnecting);
        await tester.pump();
        expect(room.messages.length, count);
        expect(field.controller!.text, editing.text);
        expect(draft.reply, same(room.messages.first));
        tester.view.physicalSize = const Size(390, 900);
        state.setConnection(ConnectionStatus.connected);
        await tester.pumpAndSettle();
        expect(tester.state(find.byType(ChatPanel)), same(chat));
        expect(field.focusNode!.hasPrimaryFocus, isTrue);
        expect(field.controller!.value, editing);
        expect(tester.state(find.byType(RoomVideoSurface)), same(player));
        expect(state.sourceRevision, revision);
      }
      field.onSubmitted!(field.controller!.text);
      await tester.pump();
      expect(room.messages.length, count + 1);
      expect(room.messages.last.text, 'Reply नमस्ते 1440.0');
      expect(room.messages.last.replyTo!.id, room.messages.first.id);
      expect(field.controller!.text, isEmpty);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  windowsPrismTestWidgets(
    'owner R1 Theatre and a covered room defer reading through inactivity',
    (tester) async {
      final api = ReactionApi();
      final state = ReactionState(api);
      await independentRoom(tester, supplied: state, width: 1440);
      final room = state.activeRoom!;
      state.online = true;
      state.openRoom(room, preservePlayback: true);
      state.setConnection(ConnectionStatus.connected);
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'Do not submit yet');
      final initial = room.messages.length;
      Future<void> incoming(int sequence) async {
        api.events.add({
          'type': 'chat',
          'data': {
            'id': 'owner-unseen-$sequence',
            'sender_id': 'guest',
            'sender_name': 'Guest',
            'sender_avatar': 'ice',
            'body': 'Owner incoming $sequence',
            'created_at': DateTime.now().toIso8601String(),
          },
        });
        await tester.pumpAndSettle();
        expect(room.messages.length, initial + sequence);
        expect(room.unread, sequence);
        field.onSubmitted!(field.controller!.text);
        expect(field.controller!.text, 'Do not submit yet');
        expect(room.messages.length, initial + sequence);
      }

      await tester.tap(find.byTooltip('Theatre'));
      await tester.pumpAndSettle();
      await incoming(1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(390, 900);
      await tester.pumpAndSettle();
      await incoming(2);
      await independentTab(tester, 'Queue');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await incoming(3);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(room.unread, 0);
      expect(find.text('Owner incoming 3'), findsOneWidget);
      expect(field.controller!.text, 'Do not submit yet');
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  for (final resumeFirst in [true, false]) {
    windowsPrismTestWidgets(
      'owner R2 embedded and modal Voice split coverage resumeFirst=$resumeFirst',
      (tester) async {
        final state = ReactionState(ReactionApi());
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
          width: 1440,
        );
        state.online = true;
        final media = state.media..room = room.id;
        addTearDown(() => media.room = null);
        media.changed();
        await independentTab(tester, 'Voice');
        final embedded = tester.state(find.byType(VoicePanel));
        final player = tester.state(find.byType(RoomVideoSurface));
        await tester.tap(find.byTooltip('Invite'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Group voice'));
        await tester.pumpAndSettle();
        final modal = find.byWidgetPredicate(
          (widget) => widget is VoicePanel && !widget.embedded,
        );
        final modalState = tester.state(modal);
        final navigator = Navigator.of(tester.element(modal));
        final builds = <bool, int>{};
        var playerBuilds = 0;
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          final widget = element.widget;
          if (widget is RoomVideoSurface) playerBuilds++;
          if (widget is VoicePanel) {
            builds.update(
              widget.embedded,
              (count) => count + 1,
              ifAbsent: () => 1,
            );
          }
        };
        addTearDown(() => debugOnRebuildDirtyWidget = null);
        Future<void> sample(int value, {bool? activeEmbedded}) async {
          builds.clear();
          playerBuilds = 0;
          media.rtt = value;
          media.levels = {room.participants.first.id: value / 100};
          media.changed();
          await tester.pump();
          expect(room.participants.first.level, value / 100);
          expect(playerBuilds, 0);
          expect(builds, <bool, int>{
            if (activeEmbedded != null) activeEmbedded: 1,
          });
        }

        await sample(10, activeEmbedded: false);
        await tester.tap(
          find.descendant(
            of: modal,
            matching: find.widgetWithText(
              PopupMenuButton<String>,
              'Voice microphone',
            ),
          ),
        );
        await tester.pumpAndSettle();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pumpAndSettle();
        await sample(20);
        void resume() => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        if (resumeFirst) {
          resume();
        } else {
          navigator.pop();
        }
        await tester.pumpAndSettle();
        await sample(30);
        media.input = 'Owner updated device';
        media.changed();
        await tester.pumpAndSettle();
        await sample(40);
        if (resumeFirst) {
          navigator.pop();
        } else {
          resume();
        }
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: modal,
            matching: find.text('Owner updated device'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: modal,
            matching: find.text('${media.status} · 40 ms'),
          ),
          findsOneWidget,
        );
        await sample(50, activeEmbedded: false);
        navigator.pop();
        await tester.pumpAndSettle();
        expect(modalState.mounted, isFalse);
        expect(tester.state(find.byType(VoicePanel)), same(embedded));
        expect(tester.state(find.byType(RoomVideoSurface)), same(player));
        await sample(60, activeEmbedded: true);
        debugOnRebuildDirtyWidget = null;
        await tester.pumpWidget(const SizedBox.shrink());
        media.changed();
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
