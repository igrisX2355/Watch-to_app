import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';
import 'package:watchto/widgets/chat_panel.dart';
import 'package:watchto/widgets/glass_surface.dart';

void main() {
  ChatMessage sample(String text, {ChatMessage? quote, bool system = false}) =>
      ChatMessage(
        id: text,
        authorId: 'sam',
        authorName: 'Sam with a very long participant name',
        avatarSeed: '',
        text: text,
        time: DateTime(2026, 12, 25, 23, 55),
        replyTo: quote,
        isSystem: system,
      );

  Future<AppState> render(
    WidgetTester tester,
    List<ChatMessage> content, {
    bool light = false,
    double scale = 1,
    double height = 568,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(320, height);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final state = AppState()..setDisplayName('Meera');
    addTearDown(state.dispose);
    final room = MockService().featuredRoom();
    room.messages
      ..clear()
      ..addAll(content);
    state.openRoom(room);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: light ? AppTheme.light() : AppTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(scale),
            ),
            child: child!,
          ),
          home: Scaffold(body: ChatPanel(room: room, embedded: true)),
        ),
      ),
    );
    return state;
  }

  testWidgets('narrow chat lays out mixed scripts, quotes and long content', (
    tester,
  ) async {
    final long = 'frame' * 50;
    final messages = [
      sample('x'),
      sample('😵‍💫'),
      sample('❤️‍🔥 😵‍💫 🎥'),
      sample('😍'),
      sample(long),
      sample('https://example.test/$long'),
      sample('First paragraph\n\nAnother line\nLast line'),
      sample('क्या सीन है! • What a scene!'),
      sample('يا لها من لقطة!'),
      sample('Reply', quote: sample('🍿')),
      sample('Great shot', quote: sample('Very long quote $long')),
      sample('Sam joined the room', system: true),
      sample('Message not confirmed. Check connection.', system: true),
    ];
    await render(tester, messages, scale: 1.6, light: true);
    expect(find.text('x'), findsNothing);
    final history = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    );
    for (final message in messages.reversed) {
      final row = message.text == '😍'
          ? find.bySemanticsLabel(RegExp('Love it reaction'))
          : find.text(message.text);
      await tester.scrollUntilVisible(row, 200, scrollable: history);
      expect(tester.takeException(), isNull);
    }
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byTooltip('Send').hitTestable(), findsOneWidget);
  });

  testWidgets('multi-reaction targets wrap, advertise selection and toggle', (
    tester,
  ) async {
    final message = sample('Scene');
    final state = await render(tester, [message], scale: 1.55);
    message.reactions.addAll({
      '💜': {state.self!.id, 'sam'},
      '🔥': {for (var index = 0; index < 1234; index++) '$index'},
      '😂': {'sam'},
      '🍿': {'sam'},
    });
    state.reactionFailed = true;
    state.setConnection(ConnectionStatus.reconnecting);
    await tester.pump();
    expect(find.textContaining('Change undone'), findsOneWidget);
    expect(find.text('1234'), findsOneWidget);
    final button = find.widgetWithText(TextButton, '2');
    expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(48));
    expect(
      tester.getSemantics(button),
      isSemantics(isSelected: true, hasSelectedState: true),
    );
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 350));
    expect(message.reactions['💜'], equals({'sam'}));
  });

  testWidgets('reply and focus fit a short panel without sending whitespace', (
    tester,
  ) async {
    final state = await render(
      tester,
      [sample('Hi')],
      height: 168,
      scale: 1.55,
    );
    await tester.longPress(find.text('Hi'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Reply'));
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(ListView)).height,
      greaterThanOrEqualTo(48),
    );
    final field = find.byType(TextField);
    final before = tester.getRect(field);
    await tester.enterText(field, '   ');
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    expect(state.activeRoom!.messages, hasLength(1));
    expect(tester.getRect(field), before);
    await tester.tap(find.byTooltip('Cancel reply'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Cancel reply'), findsNothing);
    expect(
      tester.getSize(find.byTooltip('Send')).shortestSide,
      greaterThanOrEqualTo(48),
    );
  });

  testWidgets('only an explicit local filter survives normal motion', (
    tester,
  ) async {
    for (final reduced in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: const Center(
              child: GlassSurface(
                blur: 10,
                child: SizedBox.square(dimension: 64),
              ),
            ),
          ),
        ),
      );
      expect(
        find.byType(BackdropFilter),
        reduced ? findsNothing : findsOneWidget,
      );
      if (!reduced) {
        expect(
          find.ancestor(
            of: find.byType(BackdropFilter),
            matching: find.byType(ClipRRect),
          ),
          findsOneWidget,
        );
      }
    }
  });
}
