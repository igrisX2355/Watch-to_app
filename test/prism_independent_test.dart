import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/app.dart';
import 'package:watchto/screens/join_room_screen.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/prism_lobby.dart';
import 'package:watchto/soul_night/themes.dart';
import 'package:watchto/soul_night/v2_tokens.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/widgets/room_video_surface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = File('/system/fonts/Roboto-Regular.ttf');
    if (font.existsSync()) {
      await (FontLoader('Roboto')..addFont(
            Future.value(ByteData.sublistView(font.readAsBytesSync())),
          ))
          .load();
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  });

  Future<void> boot(
    WidgetTester tester, {
    double width = 390,
    double scale = 1,
    Map<String, Object> appearance = const {
      'experience': 'prismGlass',
      'prismMotion': 'reduced',
    },
  }) async {
    SharedPreferences.setMockInitialValues({
      'displayName': 'Independent reviewer',
      AppearanceController.preferenceKey: jsonEncode(appearance),
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 1000);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      const RepaintBoundary(
        key: ValueKey('independent-prism-capture'),
        child: WatchtoApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
  }

  Future<void> reveal(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(
      target,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('independent real settings persist after app destruction', (
    tester,
  ) async {
    await boot(tester);
    await tester.tap(find.text('Style'));
    await tester.pumpAndSettle();
    await reveal(tester, find.byKey(const ValueKey('prism-readability')));
    await tester.tap(find.byKey(const ValueKey('prism-readability')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('prism-reduced-motion')));
    await tester.pumpAndSettle();
    final preferences = await SharedPreferences.getInstance();
    final stored = jsonDecode(
      preferences.getString(AppearanceController.preferenceKey)!,
    ) as Map<String, dynamic>;
    expect(stored['prismReadability'], isTrue);
    expect(stored['prismMotion'], 'balanced');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const WatchtoApp());
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    final appearance = tester
        .widget<AppScope>(find.byType(AppScope))
        .notifier!
        .appearance;
    expect(appearance.prism, isTrue);
    expect(appearance.prismReadability, isTrue);
    expect(appearance.prismMotion, SoulMotion.balanced);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('independent classic light and dark survive theme cycling', (
    tester,
  ) async {
    await boot(tester);
    final appearance = tester
        .widget<AppScope>(find.byType(AppScope))
        .notifier!
        .appearance;
    for (final brightness in [ThemeMode.light, ThemeMode.dark]) {
      appearance.update(
        experience: UiExperience.classic,
        brightness: brightness,
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        brightness,
      );
      appearance.update(experience: UiExperience.prismGlass);
      await tester.pumpAndSettle();
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.light,
      );
      appearance.update(experience: UiExperience.soulNight);
      await tester.pump();
      appearance.update(experience: UiExperience.classic);
      await tester.pumpAndSettle();
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        brightness,
      );
    }
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('independent home contrast and settings ink backing pairs', (
    tester,
  ) async {
    await boot(tester);
    final semantics = tester.ensureSemantics();
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await tester.tap(find.text('Style'));
    await tester.pumpAndSettle();
    await reveal(tester, find.byKey(const ValueKey('prism-readability')));
    if (const bool.fromEnvironment('PRISM_INDEPENDENT_CAPTURE')) {
      await expectLater(
        find.byKey(const ValueKey('independent-prism-capture')),
        matchesGoldenFile('../build/task12-test/settings-contrast.png'),
      );
    }
    final label = tester.widget<Text>(find.text('EFFECTS PROFILE'));
    expect(label.style!.color, PrismTokens.ink);
    for (final background in const [
      Color(0xffb1acf0),
      Color(0xffacdef4),
      Color(0xffffbfa4),
      Color(0xffa4ccf5),
      PrismTokens.solidGlass,
    ]) {
      expect(
        (background.computeLuminance() + .05) /
            (label.style!.color!.computeLuminance() + .05),
        greaterThanOrEqualTo(4.5),
      );
    }
    semantics.dispose();
  });

  testWidgets('independent room survives in-place theme transitions', (
    tester,
  ) async {
    await boot(tester);
    final state = tester.widget<AppScope>(find.byType(AppScope)).notifier!;
    final room = state.rooms.first..playing = false;
    final video = room.video;
    await reveal(tester, find.text('Enter room'));
    await tester.tap(find.text('Enter room'));
    await tester.pumpAndSettle();
    for (final experience in [
      UiExperience.classic,
      UiExperience.soulNight,
      UiExperience.prismGlass,
    ]) {
      state.appearance.update(experience: experience);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(state.activeRoom, same(room));
      expect(state.activeRoom!.video, same(video));
      expect(state.activeRoom!.playing, isFalse);
      expect(find.byType(RoomVideoSurface), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'independent untrusted room name stays plain text at large scale',
    (tester) async {
      await boot(tester, width: 320, scale: 2);
      final state = tester.widget<AppScope>(find.byType(AppScope)).notifier!;
      final room = state.rooms.first;
      final name = '<script>not executable</script> ${'Room name ' * 24}';
      room.name = name;
      await tester.tap(find.text('Rooms').last);
      await tester.pumpAndSettle();
      expect(find.text(name), findsOneWidget);
      final label = tester.widget<Text>(find.text(name));
      expect(label.data, name);
      expect(label.textSpan, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('independent large text theme sheet and keyboard return', (
    tester,
  ) async {
    await boot(tester, width: 320, scale: 2);
    showThemes(tester.element(find.text('GOOD')));
    await tester.pumpAndSettle();
    await reveal(tester, find.byKey(const ValueKey('prism-readability')));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Join with code'));
    await tester.tap(find.text('Join with code'));
    await tester.pumpAndSettle();
    expect(find.byType(JoinRoomScreen), findsOneWidget);
    await tester.tap(find.byType(TextField).first);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    tester.view.resetViewInsets();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(PrismLobby), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (width, scale) in [
    (390.0, 2.0),
    (768.0, 1.0),
    (1024.0, 1.0),
    (1440.0, 1.0),
  ]) {
    testWidgets('independent whole slice width $width text $scale', (
      tester,
    ) async {
      await boot(tester, width: width, scale: scale);
      Future<void> capture(String surface) async {
        if (!const bool.fromEnvironment('PRISM_INDEPENDENT_CAPTURE')) return;
        await expectLater(
          find.byKey(const ValueKey('independent-prism-capture')),
          matchesGoldenFile(
            '../build/task12-test/$surface-${width.toInt()}-$scale.png',
          ),
        );
      }

      await capture('home');
      await tester.tap(find.text('Rooms').last);
      await tester.pumpAndSettle();
      expect(find.byType(PrismRooms), findsOneWidget);
      expect(tester.takeException(), isNull);
      await capture('rooms');
      final semantics = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
      await tester.tap(find.text('Style'));
      await tester.pumpAndSettle();
      await capture('settings');
      await reveal(tester, find.byKey(const ValueKey('prism-readability')));
      expect(tester.takeException(), isNull);
    });
  }
}
