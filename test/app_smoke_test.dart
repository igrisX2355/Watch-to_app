import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/app.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/theme/app_theme.dart';
import 'package:watchto/screens/room_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('first launch saves name and opens the Soul Night lobby', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const WatchtoApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('What should we call you?'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '  Meera  ');
    await tester.tap(find.text('Start watching'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Lobby'), findsWidgets);
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).title, 'Soul Watch');
    expect((await SharedPreferences.getInstance()).getString('displayName'), 'Meera');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const WatchtoApp());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('What should we call you?'), findsNothing);
    expect(find.text('Lobby'), findsWidgets);
    expect(tester.widget<AppScope>(find.byType(AppScope)).notifier!.user!.name, 'Meera');
  });

  testWidgets('watch room renders (desktop)', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final state = AppState();
    addTearDown(state.dispose);
    state.setDisplayName('Tester');
    state.openRoom(MockService().featuredRoom());

    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(theme: AppTheme.dark(), home: const RoomScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.textContaining('Friday Noir'), findsWidgets);
    expect(find.text('Invite'), findsOneWidget);
    expect(find.byType(Slider), findsWidgets);
  });
}
