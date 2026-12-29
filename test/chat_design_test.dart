import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/chat_atmosphere.dart';
import 'package:watchto/soul_night/sky.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';
import 'package:watchto/widgets/chat_panel.dart';

void main() {
  Future<AppState> showChat(WidgetTester tester, {bool night = true,
      bool reduced = false, double textScale = 1}) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState()..setDisplayName('Meera');
    addTearDown(state.dispose);
    state.openRoom(MockService().featuredRoom());
    state.appearance.update(
      experience: night ? UiExperience.soulNight : UiExperience.classic,
      motion: reduced ? SoulMotion.reduced : SoulMotion.balanced,
    );
    await tester.pumpWidget(AppScope(state: state,
      child: AppearanceScope(appearance: state.appearance,
        child: MaterialApp(theme: night ? AppTheme.soulNight() : AppTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!),
          home: Scaffold(body: night
              ? NightSky(child: ChatPanel(room: state.activeRoom!))
              : ChatPanel(room: state.activeRoom!)),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 250));
    return state;
  }

  testWidgets('Soul decoration leaves sending and playback state independent', (tester) async {
    final state = await showChat(tester);
    final room = state.activeRoom!;
    final source = state.sourceRevision;
    final playing = room.playing;
    final position = room.positionMs;
    expect(find.byType(SoulChatBackdrop), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'A little starlight ✨');
    await tester.tap(find.byTooltip('Send'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('A little starlight ✨'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(state.sourceRevision, source);
    expect(room.positionMs, position);
    expect(room.playing, playing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('classic chat does not gain Soul decoration', (tester) async {
    await showChat(tester, night: false);
    expect(find.byType(SoulChatBackdrop), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('high DPI reduced-motion chat handles large text and resize', (tester) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(640, 1280);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = await showChat(tester, reduced: true, textScale: 1.6);
    await tester.enterText(find.byType(TextField), 'Keep this draft 💜');
    for (final size in [const Size(780, 1688), const Size(2880, 1800)]) {
      tester.view.physicalSize = size;
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Keep this draft 💜');
      expect(tester.takeException(), isNull);
    }
    state.appearance.update(toggle: SoulFeature.stars);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
