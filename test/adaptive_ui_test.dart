import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/screens/room_screen.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';
import 'package:watchto/widgets/room_video_surface.dart';

void main() {
  Future<AppState> render(
    WidgetTester tester,
    Size viewport, {
    double scale = 1,
  }) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1;
    final state = AppState()..setDisplayName('Meera');
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      state.dispose();
    });
    state.watchAlone(MockService().trending()[1]);
    state.startWatchParty();
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: const RoomScreen(),
        ),
      ),
    );
    return state;
  }

  testWidgets('draft and player survive portrait to landscape rotation', (
    tester,
  ) async {
    final state = await render(tester, const Size(390, 844));
    final player = find.byType(RoomVideoSurface);
    final original = tester.state(player);
    await tester.enterText(find.byType(TextField), 'Still here');
    tester.view.physicalSize = const Size(844, 390);
    await tester.pump();
    expect(tester.state(player), same(original));
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    expect(state.activeRoom!.messages.last.text, 'Still here');
  });

  testWidgets('compact room remains usable during reconnect at large text', (
    tester,
  ) async {
    final state = await render(tester, const Size(320, 568), scale: 1.55);
    state.setConnection(ConnectionStatus.reconnecting);
    await tester.pump();
    expect(find.textContaining('Reconnecting'), findsOneWidget);
    expect(find.byTooltip('Send').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Voice'));
    await tester.pump();
    await tester.tap(find.byTooltip('Deafen'));
    await tester.pump();
    expect(state.self!.voiceState, VoiceState.deafened);
  });

  testWidgets('two desktop panels leave playback and theatre reachable', (
    tester,
  ) async {
    final state = await render(tester, const Size(1024, 660));
    state.togglePeople();
    await tester.pump();
    expect(find.text('Live chat'), findsOneWidget);
    expect(find.text('People'), findsOneWidget);
    expect(find.byTooltip('Fullscreen').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Theatre'));
    await tester.pump();
    expect(find.text('Live chat'), findsNothing);
    expect(state.chatOpen && state.peopleOpen, isTrue);
    await tester.tap(find.byTooltip('Theatre'));
    await tester.pump();
    expect(find.text('Live chat'), findsOneWidget);
  });
}
