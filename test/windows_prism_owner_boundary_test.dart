import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/app.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/screens/app_shell.dart';
import 'package:watchto/screens/room_screen.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/prism_cinema.dart';
import 'package:watchto/soul_night/prism_lobby.dart';
import 'package:watchto/soul_night/prism_settings.dart';
import 'package:watchto/soul_night/prism_social_activity.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/widgets/chat_panel.dart';
import 'package:watchto/widgets/room_settings_sheet.dart';
import 'package:watchto/widgets/room_video_surface.dart';

import 'support/windows_prism_fonts.dart';
import 'windows_prism_room_independent_test.dart'
    show independentRoom, independentTab;

Finder get _chat => find.byType(ChatPanel, skipOffstage: false);

TextField _composer(WidgetTester tester) => tester.widget<TextField>(
  find.descendant(
    of: _chat,
    matching: find.byType(TextField, skipOffstage: false),
  ),
);

ScrollController _history(WidgetTester tester) => tester
    .widget<ListView>(
      find.descendant(
        of: _chat,
        matching: find.byType(ListView, skipOffstage: false),
      ),
    )
    .controller!;

Future<AppState> _historyRoom(WidgetTester tester, double width) async {
  final state = await independentRoom(
    tester,
    width: width,
    motion: SoulMotion.full,
  );
  state.activeRoom!.messages
    ..clear()
    ..addAll(
      List.generate(
        80,
        (index) => ChatMessage(
          id: 'owner-boundary-$index',
          authorId: 'guest',
          authorName: 'Boundary guest',
          avatarSeed: 'ice',
          text: 'Boundary history $index',
          time: DateTime(2026, 12, 30, 10, index),
        ),
      ),
    );
  state.setConnection(ConnectionStatus.connected);
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), 'Boundary draft');
  _history(tester).jumpTo(180);
  await tester.pumpAndSettle();
  return state;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadWindowsPrismFonts);

  for (final width in [320.0, 768.0, 1024.0, 1440.0]) {
    windowsPrismTestWidgets(
      'owner IME composing selection survives combined live changes at $width',
      (tester) async {
        final state = await _historyRoom(tester, width);
        final chat = tester.state(_chat);
        final player = tester.state(find.byType(RoomVideoSurface));
        final controller = _composer(tester).controller!;
        final focus = _composer(tester).focusNode!;
        final scroll = _history(tester);
        final revision = state.sourceRevision;
        const editing = TextEditingValue(
          text: 'Boundary नमस्ते draft',
          selection: TextSelection(baseOffset: 9, extentOffset: 15),
          composing: TextRange(start: 9, end: 15),
        );
        tester.testTextInput.updateEditingValue(editing);
        await tester.pump();
        expect(controller.value, editing);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        for (final step in [0, 1, 2, 3]) {
          tester.view.physicalSize = Size(
            [768.0, 1024.0, 1440.0, 320.0][step],
            900,
          );
          tester.view.viewInsets = FakeViewPadding(
            bottom: step.isEven ? 280 : 0,
          );
          tester.platformDispatcher.textScaleFactorTestValue = step.isEven
              ? 2
              : 1;
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              FakeAccessibilityFeatures(
                highContrast: step == 0,
                disableAnimations: step == 1,
              );
          state.appearance.update(
            prismMotion: step == 2 ? SoulMotion.reduced : SoulMotion.full,
            prismReadability: step == 3,
          );
          await tester.pumpAndSettle();
          expect(tester.state(_chat), same(chat));
          expect(tester.state(find.byType(RoomVideoSurface)), same(player));
          expect(_composer(tester).controller, same(controller));
          expect(_composer(tester).focusNode, same(focus));
          expect(focus.hasFocus, isTrue);
          expect(controller.value, editing);
          expect(_history(tester), same(scroll));
          expect(scroll.offset, 180);
          expect(state.sourceRevision, revision);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final tab in ['People', 'Voice']) {
    windowsPrismTestWidgets(
      'owner hidden chat survives $tab changes and restores Windows focus',
      (tester) async {
        final state = await _historyRoom(tester, 1440);
        final chat = tester.state(_chat);
        final player = tester.state(find.byType(RoomVideoSurface));
        final field = _composer(tester);
        final scroll = _history(tester);
        final revision = state.sourceRevision;
        field.controller!.selection = const TextSelection(
          baseOffset: 2,
          extentOffset: 9,
        );
        final editing = field.controller!.value;
        await independentTab(tester, tab);
        expect(TickerMode.valuesOf(tester.element(_chat)).enabled, isFalse);
        tester.view.physicalSize = const Size(320, 900);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        state.appearance.update(
          prismMotion: SoulMotion.reduced,
          prismReadability: true,
        );
        await tester.pumpAndSettle();
        expect(tester.state(_chat), same(chat));
        expect(field.controller!.value, editing);
        expect(scroll.offset, 180);
        await independentTab(tester, 'Chat');
        expect(_composer(tester).focusNode, same(field.focusNode));
        expect(field.focusNode!.hasFocus, isTrue);
        expect(
          field.controller!.value,
          editing.copyWith(
            selection: TextSelection(
              baseOffset: 0,
              extentOffset: editing.text.length,
            ),
          ),
        );
        expect(tester.state(find.byType(RoomVideoSurface)), same(player));
        expect(state.sourceRevision, revision);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final sheet in ['Queue', 'Search', 'Reactions', 'Room settings']) {
    windowsPrismTestWidgets(
      'owner open $sheet retains route and room state across live changes',
      (tester) async {
        final state = await _historyRoom(tester, 1440);
        final chat = tester.state(_chat);
        final player = tester.state(find.byType(RoomVideoSurface));
        final field = _composer(tester);
        final scroll = _history(tester);
        final revision = state.sourceRevision;
        if (sheet == 'Queue') {
          await independentTab(tester, sheet);
        } else if (sheet == 'Room settings') {
          showRoomSettings(
            tester.element(find.byType(RoomScreen)),
            state.activeRoom!,
          );
          await tester.pumpAndSettle();
        } else {
          await tester.tap(
            find.byTooltip(
              sheet == 'Search' ? 'Search & play in this room' : sheet,
            ),
          );
          await tester.pumpAndSettle();
        }
        final surface = sheet == 'Search'
            ? find.byType(PrismSocialActivity)
            : find.byType(PrismRoomSheet);
        expect(surface, findsOneWidget);
        final route = ModalRoute.of(tester.element(surface));
        final surfaceElement = tester.element(surface);
        TextEditingController? searchController;
        if (sheet == 'Search') {
          final search = find
              .descendant(of: surface, matching: find.byType(TextField))
              .first;
          await tester.enterText(search, 'Pending search boundary');
          searchController = tester.widget<TextField>(search).controller!;
          searchController.selection = const TextSelection.collapsed(offset: 7);
        }
        for (final width in [768.0, 1024.0, 320.0, 1440.0]) {
          tester.view.physicalSize = Size(width, 900);
          tester.view.viewInsets = const FakeViewPadding(bottom: 160);
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          state.appearance.update(
            prismMotion: SoulMotion.reduced,
            prismReadability: true,
          );
          await tester.pumpAndSettle();
          expect(tester.element(surface), same(surfaceElement));
          expect(ModalRoute.of(tester.element(surface)), same(route));
          expect(route!.isCurrent, isTrue);
          expect(tester.state(_chat), same(chat));
          expect(
            tester.state(find.byType(RoomVideoSurface, skipOffstage: false)),
            same(player),
          );
          expect(field.controller!.text, 'Boundary draft');
          expect(scroll.offset, 180);
          expect(state.sourceRevision, revision);
          expect(TickerMode.valuesOf(tester.element(_chat)).enabled, isFalse);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(find.byTooltip('Close').hitTestable(), findsOneWidget);
          if (searchController != null) {
            expect(searchController.text, 'Pending search boundary');
            expect(searchController.selection.extentOffset, 7);
          }
          expect(tester.takeException(), isNull);
        }
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(tester.state(_chat), same(chat));
        expect(_composer(tester).controller, same(field.controller));
        expect(scroll.offset, 180);
        expect(TickerMode.valuesOf(tester.element(_chat)).enabled, isTrue);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(tester.binding.transientCallbackCount, 0);
      },
    );
  }

  windowsPrismTestWidgets(
    'owner app tab ancestry survives island breakpoint and style updates',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'displayName': 'Boundary owner',
        AppearanceController.preferenceKey: jsonEncode({
          'experience': 'prismGlass',
          'prismMotion': 'reduced',
        }),
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 900);
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(const WatchtoApp());
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      final state = tester.widget<AppScope>(find.byType(AppScope)).notifier!;
      final shell = tester.state(find.byType(AppShell));
      final lobby = tester.state(find.byType(PrismLobby));
      final positions = <int, ScrollPosition>{};
      final elements = <int, Element>{};
      for (final (index, label) in ['Explore', 'Rooms', 'Style'].indexed) {
        await tester.tap(
          find.descendant(
            of: find.byType(PrismDock),
            matching: find.text(label),
          ),
        );
        await tester.pumpAndSettle();
        final page = switch (index) {
          0 => find.byType(PrismLobby),
          1 => find.byType(PrismRooms),
          _ => find.byType(PrismSettings),
        };
        elements[index] = tester.element(page);
        positions[index] = tester
            .state<ScrollableState>(
              find
                  .descendant(of: page, matching: find.byType(Scrollable))
                  .first,
            )
            .position;
      }
      for (final width in [768.0, 1024.0, 1440.0, 320.0]) {
        tester.view.physicalSize = Size(width, 900);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        state.appearance.update(prismReadability: width != 320);
        await tester.pumpAndSettle();
        for (final (index, label) in ['Explore', 'Rooms', 'Style'].indexed) {
          await tester.tap(
            find.descendant(
              of: find.byType(PrismDock),
              matching: find.text(label),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.state(find.byType(AppShell)), same(shell));
          expect(
            tester.state(find.byType(PrismLobby, skipOffstage: false)),
            same(lobby),
          );
          expect(elements[index]!.mounted, isTrue);
          expect(TickerMode.valuesOf(elements[index]!).enabled, isTrue);
          final current = tester
              .state<ScrollableState>(
                find
                    .descendant(
                      of: find.byElementPredicate(
                        (element) => identical(element, elements[index]),
                      ),
                      matching: find.byType(Scrollable),
                    )
                    .first,
              )
              .position;
          expect(current, same(positions[index]));
          for (final other in [0, 1, 2].where((other) => other != index)) {
            expect(TickerMode.valuesOf(elements[other]!).enabled, isFalse);
          }
          expect(tester.takeException(), isNull);
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  windowsPrismTestWidgets(
    'owner level notifications leave the Windows player subtree clean',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'displayName': 'Boundary owner',
        AppearanceController.preferenceKey: jsonEncode({
          'experience': 'prismGlass',
          'prismMotion': 'reduced',
        }),
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 900);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const WatchtoApp());
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      final state = tester.widget<AppScope>(find.byType(AppScope)).notifier!;
      final room = state.rooms.first..playing = false;
      await tester.ensureVisible(find.text('Enter room'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enter room'));
      await tester.pumpAndSettle();
      expect(state.activeRoom, same(room));
      expect(find.byType(AppShell, skipOffstage: false), findsOneWidget);
      await independentTab(tester, 'Voice');
      final player = tester.state(find.byType(RoomVideoSurface));
      final cinema = tester.state(find.byType(PrismCinema));
      final revision = state.sourceRevision;
      final rebuilt = <String, int>{};
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        final name = element.widget.runtimeType.toString();
        rebuilt.update(name, (value) => value + 1, ifAbsent: () => 1);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      final originalRoom = state.media.room;
      state.media.room = room.id;
      for (var index = 0; index < 8; index++) {
        state.media.levels = {room.participants.first.id: index / 8};
        state.media.changed();
        await tester.pump();
        expect(room.participants.first.level, index / 8);
      }
      state.media.room = originalRoom;
      debugOnRebuildDirtyWidget = null;
      final protectedNames = [
        'RoomScreen',
        'CinemaPlayer',
        'RoomVideoSurface',
        'AppShell',
      ];
      final observed = {
        for (final name in [
          ...protectedNames,
          'PrismCinema',
          'DesktopSurface',
          'ChatPanel',
          'VoicePanel',
          'PrismPresence',
        ])
          name: rebuilt[name] ?? 0,
      };
      debugPrint('OWNER_LEVEL_REBUILDS $observed');
      expect(rebuilt['VoicePanel'], greaterThan(0));
      expect(tester.state(find.byType(RoomVideoSurface)), same(player));
      expect(tester.state(find.byType(PrismCinema)), same(cinema));
      expect(state.sourceRevision, revision);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(
        {for (final name in protectedNames) name: rebuilt[name] ?? 0},
        {for (final name in protectedNames) name: 0},
      );
    },
  );

  windowsPrismTestWidgets(
    'owner desktop SDK control documents default select all on refocus',
    (tester) async {
      final controller = TextEditingController(text: 'Boundary draft');
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TextField(controller: controller, focusNode: focus),
          ),
        ),
      );
      await tester.showKeyboard(find.byType(TextField));
      controller.selection = const TextSelection(
        baseOffset: 2,
        extentOffset: 9,
      );
      await tester.pump();
      focus.unfocus();
      await tester.pump();
      expect(controller.selection.baseOffset, 2);
      expect(controller.selection.extentOffset, 9);
      focus.requestFocus();
      await tester.pumpAndSettle();
      expect(
        controller.selection,
        const TextSelection(baseOffset: 0, extentOffset: 14),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
