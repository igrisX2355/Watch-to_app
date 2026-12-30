import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

class _MeterProbe implements Listenable {
  _MeterProbe(this.source);
  final Listenable source;
  final listeners = <VoidCallback>[];

  @override
  void addListener(VoidCallback listener) {
    listeners.add(listener);
    source.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    listeners.remove(listener);
    source.removeListener(listener);
  }
}

class _ModalState extends ReactionState {
  _ModalState() : super(ReactionApi());

  @override
  late final _MeterProbe voiceMeters = _MeterProbe(super.voiceMeters);
}

Finder get _chat => find.byType(ChatPanel, skipOffstage: false);

TextField _composer(WidgetTester tester) => tester.widget<TextField>(
  find.descendant(
    of: _chat,
    matching: find.byType(TextField, skipOffstage: false),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadWindowsPrismFonts);

  windowsPrismTestWidgets(
    'Theatre resize withdraws hidden dock focus and retains editing state',
    (tester) async {
      final state = await independentRoom(tester, width: 1440);
      final room = state.activeRoom!;
      room.messages.addAll(
        List.generate(
          60,
          (index) => ChatMessage(
            id: 'theatre-history-$index',
            authorId: 'guest',
            authorName: 'Guest',
            avatarSeed: 'ice',
            text: 'Theatre history $index',
            time: DateTime(2026),
          ),
        ),
      );
      state.setConnection(ConnectionStatus.connected);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Theatre'));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(390, 900);
      await tester.pumpAndSettle();
      final field = _composer(tester);
      final player = tester.state(find.byType(RoomVideoSurface));
      final chat = tester.state(_chat);
      final revision = state.sourceRevision;
      final draft = tester.widget<ChatPanel>(_chat).draft!;
      draft.reply = room.messages.first;
      await tester.showKeyboard(find.byType(TextField));
      field.controller!.value = const TextEditingValue(
        text: 'Keep my reply हिन्दी',
        selection: TextSelection(baseOffset: 2, extentOffset: 9),
        composing: TextRange(start: 14, end: 19),
      );
      final editing = field.controller!.value;
      final history = tester
          .widget<ListView>(
            find.descendant(of: _chat, matching: find.byType(ListView)),
          )
          .controller!;
      history.jumpTo(160);
      await tester.pump();
      final before = room.messages.length;
      tester.view.physicalSize = const Size(1440, 900);
      await tester.pumpAndSettle();
      expect(_chat.hitTestable(), findsNothing);
      expect(field.focusNode!.hasFocus, isFalse);
      expect(field.focusNode!.canRequestFocus, isFalse);
      final theatre = tester.widget<IconButton>(
        find.byWidgetPredicate(
          (widget) => widget is IconButton && widget.tooltip == 'Theatre',
        ),
      );
      expect(theatre.focusNode!.hasPrimaryFocus, isTrue);
      field.focusNode!.requestFocus();
      await tester.pump();
      expect(field.focusNode!.hasFocus, isFalse);
      field.onSubmitted!(editing.text);
      void expectVisibleFocus() {
        final focused = FocusManager.instance.primaryFocus?.context;
        expect(focused, isNotNull);
        focused!.visitAncestorElements((ancestor) {
          final widget = ancestor.widget;
          if (widget is Offstage) expect(widget.offstage, isFalse);
          return true;
        });
      }

      for (var index = 0; index < 12; index++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expectVisibleFocus();
        expect(field.focusNode!.hasFocus, isFalse);
        expect(field.focusNode!.canRequestFocus, isFalse);
      }
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expectVisibleFocus();
      expect(field.focusNode!.hasFocus, isFalse);
      theatre.focusNode!.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(room.messages.length, before);
      expect(field.controller!.text, editing.text);
      expect(_chat.hitTestable(), findsOneWidget);
      expect(field.focusNode!.hasFocus, isTrue);
      expect(tester.state(_chat), same(chat));
      expect(tester.state(find.byType(RoomVideoSurface)), same(player));
      expect(state.sourceRevision, revision);
      expect(field.controller!.value, editing);
      expect(history.offset, 160);
      expect(draft.reply, same(room.messages.first));
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(room.messages.last.text, editing.text);
      expect(room.messages.last.replyTo!.text, room.messages.first.text);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  for (final hidden in ['People', 'Theatre']) {
    windowsPrismTestWidgets(
      'hidden $hidden chat must not mark unseen messages read',
      (tester) async {
        final api = ReactionApi();
        final state = ReactionState(api);
        await independentRoom(tester, supplied: state, width: 1440);
        final room = state.activeRoom!;
        state.online = true;
        state.openRoom(room, preservePlayback: true);
        state.setConnection(ConnectionStatus.connected);
        await tester.pumpAndSettle();
        if (hidden == 'People') {
          await independentTab(tester, 'People');
        } else {
          await tester.tap(find.byTooltip('Theatre'));
          await tester.pumpAndSettle();
        }
        api.events.add({
          'type': 'chat',
          'data': {
            'id': 'unseen-$hidden',
            'sender_id': 'guest',
            'sender_name': 'Guest',
            'sender_avatar': 'ice',
            'body': 'An unseen message',
            'created_at': DateTime.now().toIso8601String(),
          },
        });
        expect(room.unread, 1);
        await tester.pumpAndSettle();
        expect(room.unread, 1);
        if (hidden == 'People') {
          await independentTab(tester, 'Chat');
        } else {
          await tester.tap(find.byTooltip('Theatre'));
          await tester.pumpAndSettle();
        }
        expect(room.unread, 0);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final entry in ['Group voice', 'Voice settings']) {
    windowsPrismTestWidgets(
      '$entry modal meters stop covered and inactive then catch up',
      (tester) async {
        final state = _ModalState();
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
        if (entry == 'Group voice') {
          await tester.tap(find.byTooltip('Invite'));
          await tester.pumpAndSettle();
          await tester.tap(find.text(entry));
        } else {
          room.sharing = 'paused';
          state.setConnection(ConnectionStatus.connected);
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip(entry));
        }
        await tester.pumpAndSettle();
        final voice = tester.state(find.byType(VoicePanel));
        final voiceContext = tester.element(find.byType(VoicePanel));
        final navigator = Navigator.of(voiceContext);
        var builds = 0;
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          if (element.widget is VoicePanel) builds++;
        };
        addTearDown(() => debugOnRebuildDirtyWidget = null);
        Future<void> sample(int rtt, int expected) async {
          expect(state.voiceMeters.listeners, hasLength(expected));
          builds = 0;
          media.rtt = rtt;
          media.levels = {room.participants.first.id: rtt / 100};
          media.changed();
          await tester.pump();
          expect(builds, expected, reason: 'rtt=$rtt');
        }

        await sample(10, 1);
        await tester.tap(
          find.widgetWithText(PopupMenuButton<String>, 'Voice microphone'),
        );
        await tester.pumpAndSettle();
        await sample(20, 0);
        navigator.pop();
        await tester.pumpAndSettle();
        expect(find.text('${media.status} · 20 ms'), findsOneWidget);
        await sample(30, 1);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pumpAndSettle();
        await sample(40, 0);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(find.text('${media.status} · 40 ms'), findsOneWidget);
        await sample(50, 1);
        media.input = 'Updated microphone';
        media.changed();
        await tester.pumpAndSettle();
        expect(find.text('Updated microphone'), findsOneWidget);
        navigator.pop();
        await tester.pumpAndSettle();
        expect(voice.mounted, isFalse);
        await sample(60, 0);
        debugOnRebuildDirtyWidget = null;
        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
      },
    );
  }
}
