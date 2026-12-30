import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/app.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/prism_cinema.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/widgets/chat_panel.dart' show showReactions;
import 'package:watchto/widgets/room_video_surface.dart';

import 'reaction_delivery_test.dart' show ReactionApi, ReactionState;
import 'support/windows_prism_fonts.dart';
import 'windows_prism_room_test.dart' show roomHarness;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadWindowsPrismFonts);

  windowsPrismTestWidgets(
    'screen reactions retain the separate Windows wire contract',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final api = ReactionApi();
      final state = ReactionState(api);
      final fixture = await roomHarness(tester, still: true);
      final room = fixture.activeRoom!;
      state.setDisplayName('Windows host');
      state.openRoom(room);
      state.online = true;
      state.appearance.update(experience: UiExperience.prismGlass);
      addTearDown(state.dispose);
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: AppearanceScope(
            appearance: state.appearance,
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => showReactions(context, floating: true),
                    child: const Text('Screen pack'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final floating = <String>[];
      final subscription = state.floating.stream.listen(floating.add);
      addTearDown(subscription.cancel);
      final count = room.messages.length;
      await tester.tap(find.text('Screen pack'));
      await tester.pumpAndSettle();
      expect(find.text('Screen reactions'), findsOneWidget);
      await tester.tap(find.text('LOL'));
      await tester.pumpAndSettle();
      expect(api.requests, hasLength(1));
      expect(api.requests.single.message, isNull);
      expect(floating, [api.requests.single.emoji]);
      expect(room.messages.length, count);
      api.requests.single.done.complete();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets(
    'social notifications do not rebuild the desktop shell',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'displayName': 'Windows observer',
        AppearanceController.preferenceKey: jsonEncode({
          'experience': 'prismGlass',
        }),
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 1000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const WatchtoApp());
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      final state = tester.widget<AppScope>(find.byType(AppScope)).notifier!;
      var shellBuilds = 0;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (element.widget.runtimeType.toString() == 'AppShell') shellBuilds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      for (var index = 0; index < 8; index++) {
        state.setConnection(
          index.isEven
              ? ConnectionStatus.reconnecting
              : ConnectionStatus.connected,
        );
        await tester.pump();
      }
      debugOnRebuildDirtyWidget = null;
      expect(shellBuilds, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  windowsPrismTestWidgets('resizing retains the Windows stage element', (
    tester,
  ) async {
    final state = await roomHarness(tester, width: 1440, still: true);
    final prism = tester.state(find.byType(PrismCinema));
    final room = state.activeRoom;
    final revision = state.sourceRevision;
    for (final width in [768.0, 1024.0, 320.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(PrismCinema)), same(prism));
      expect(state.activeRoom, same(room));
      expect(state.sourceRevision, revision);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  windowsPrismTestWidgets(
    'theme round trips preserve the Windows player surface state',
    (tester) async {
      final state = await roomHarness(tester, width: 1440, still: true);
      state.activeRoom!.playing = false;
      state.appearance.update(motion: SoulMotion.reduced);
      await tester.pumpAndSettle();
      final surface = tester.state(find.byType(RoomVideoSurface));
      final room = state.activeRoom;
      final revision = state.sourceRevision;
      for (final experience in [
        UiExperience.classic,
        UiExperience.soulNight,
        UiExperience.prismGlass,
      ]) {
        state.appearance.update(experience: experience);
        await tester.pumpAndSettle();
        expect(tester.state(find.byType(RoomVideoSurface)), same(surface));
        expect(state.activeRoom, same(room));
        expect(state.sourceRevision, revision);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
