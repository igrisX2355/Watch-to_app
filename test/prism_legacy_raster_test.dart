import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/screens/room_screen.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';
import 'package:watchto/widgets/chat_panel.dart';
import 'package:watchto/widgets/people_panel.dart';
import 'package:watchto/widgets/voice_panel.dart';

void main() {
  for (final experience in [UiExperience.classic, UiExperience.soulNight]) {
    testWidgets('optional accepted ${experience.name} raster equivalence', (
      tester,
    ) async {
      final font = File('/system/fonts/Roboto-Regular.ttf');
      if (font.existsSync()) {
        final loader = FontLoader('Roboto');
        loader.addFont(
          Future.value(ByteData.sublistView(font.readAsBytesSync())),
        );
        await loader.load();
      }
      SharedPreferences.setMockInitialValues({});
      final state = AppState()..setDisplayName('Meera');
      addTearDown(state.dispose);
      final room = MockService().featuredRoom();
      room.messages.clear();
      room.messages.addAll([
        ChatMessage(
          id: 'old-1',
          authorId: 'guest',
          authorName: 'Guest',
          avatarSeed: 'orbit1',
          text: 'A preserved conversation.',
          time: DateTime(2026, 12, 30, 12, 20),
        ),
        ChatMessage(
          id: 'old-2',
          authorId: 'you',
          authorName: 'Meera',
          avatarSeed: 'orbit0',
          text: 'Same room, same controls.',
          isOwn: true,
          time: DateTime(2026, 12, 30, 12, 21),
        ),
      ]);
      state.openRoom(room);
      state.appearance.update(
        experience: experience,
        motion: SoulMotion.reduced,
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 900);
      addTearDown(tester.view.reset);
      Future<void> render(Widget body) async {
        await tester.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('legacy-capture'),
            child: AppScope(
              state: state,
              child: AppearanceScope(
                appearance: state.appearance,
                child: MaterialApp(
                  theme: experience == UiExperience.soulNight
                      ? AppTheme.soulNight()
                      : AppTheme.light(),
                  home: body,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 2));
        await tester.pump();
      }

      Future<void> capture(String surface) async {
        const root = String.fromEnvironment(
          'LEGACY_GOLDEN_ROOT',
          defaultValue: '../build/task-13/legacy-reference',
        );
        await expectLater(
          find.byKey(const ValueKey('legacy-capture')),
          matchesGoldenFile('$root/${experience.name}-$surface.png'),
        );
        expect(tester.takeException(), isNull);
      }

      await render(const RoomScreen());
      await capture('phone');
      tester.view.physicalSize = const Size(1440, 1000);
      await tester.pump(const Duration(milliseconds: 500));
      await capture('desktop');
      tester.view.physicalSize = const Size(390, 900);
      await render(Scaffold(body: ChatPanel(room: room)));
      await capture('chat');
      await tester.tap(find.byTooltip('Reactions'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close').hitTestable(), findsOneWidget);
      expect(find.text('Sticker studio'), findsOneWidget);
      await capture('reactions');
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close'), findsNothing);
      await render(Scaffold(body: PeoplePanel(room: room)));
      await capture('people');
      await render(Scaffold(body: VoicePanel(room: room)));
      await capture('voice');
      await tester.pumpWidget(const SizedBox.shrink());
    }, skip: !const bool.fromEnvironment('PRISM_LEGACY_CAPTURE'));
  }
}
