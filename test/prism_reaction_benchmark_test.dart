import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/prism_social_activity.dart';
import 'package:watchto/soul_night/prism_widgets.dart';
import 'package:watchto/soul_night/themes.dart';
import 'package:watchto/widgets/chat_panel.dart';

import 'prism_room_test.dart' show roomHarness;

void main() {
  for (final experience in [UiExperience.prismGlass, UiExperience.nightscape]) {
    testWidgets(
      '$experience appearance opens without per-choice Material trees',
      (tester) async {
        final state = await roomHarness(tester, experience: experience);
        state.activeRoom!.playing = false;
        await tester.pumpAndSettle();
        var builds = 0;
        debugOnRebuildDirtyWidget = (element, _) => builds++;
        addTearDown(() => debugOnRebuildDirtyWidget = null);
        final result = showThemes(tester.element(find.byType(ChatPanel)));
        await tester.pumpAndSettle();
        debugOnRebuildDirtyWidget = null;
        final sheet = find.byType(PrismSheet);
        final materialButtons = find.descendant(
          of: sheet,
          matching: find.byType(TextButton),
        );
        debugPrint(
          'APPEARANCE_SAMPLE $experience builds=$builds buttons=${materialButtons.evaluate().length}',
        );
        final choice = find.text('Rich');
        await tester.ensureVisible(choice);
        await tester.pumpAndSettle();
        Focus.of(tester.element(choice)).requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(state.appearance.livingTier, LivingTier.rich);
        expect(materialButtons, findsNothing);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        await result;
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      '$experience keyboard and tab changes isolate stable controls',
      (tester) async {
        final state = await roomHarness(tester, experience: experience);
        state.activeRoom!.playing = false;
        await tester.tap(find.byType(TextField));
        await tester.pumpAndSettle();
        var inviteBuilds = 0;
        final buttons = <String>[];
        debugOnRebuildDirtyWidget = (element, _) {
          final widget = element.widget;
          if (widget is IconButton && widget.tooltip == 'Invite') {
            inviteBuilds++;
          }
          if (widget is PrismAction) buttons.add(widget.label);
        };
        addTearDown(() => debugOnRebuildDirtyWidget = null);
        for (final bottom in [40.0, 120.0, 200.0, 270.0, 160.0, 80.0, 0.0]) {
          tester.view.viewInsets = FakeViewPadding(bottom: bottom);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pumpAndSettle();
        buttons.clear();
        await tester.tap(find.widgetWithText(PrismAction, 'People'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        var frostPaints = 0;
        debugOnProfilePaint = (renderObject) {
          if (renderObject is RenderBackdropFilter) frostPaints++;
        };
        addTearDown(() => debugOnProfilePaint = null);
        for (var frame = 0; frame < 8; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        debugOnProfilePaint = null;
        await tester.pumpAndSettle();
        debugOnRebuildDirtyWidget = null;
        debugPrint(
          'DOCK_SAMPLE $experience header=$inviteBuilds tabs=$buttons',
        );
        expect(buttons, containsAll(['People', 'Chat']));
        expect(buttons, isNot(contains('Queue')));
        expect(buttons, isNot(contains('Voice')));
        expect(inviteBuilds, 0);
        expect(frostPaints, 0);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      '$experience reaction categories support keyboard and cancellation',
      (tester) async {
        final state = await roomHarness(
          tester,
          experience: experience,
          still: true,
        );
        final room = state.activeRoom!..playing = false;
        final count = room.messages.length;
        await tester.tap(find.byTooltip('Reactions'));
        await tester.pumpAndSettle();
        final cinema = find.text('Cinema');
        Focus.of(tester.element(cinema)).requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(find.text('Popcorn'), findsOneWidget);
        final held = await tester.startGesture(
          tester.getCenter(find.text('Popcorn')),
        );
        await tester.tap(find.text('Desi'));
        await tester.pump();
        await held.up();
        await tester.pumpAndSettle();
        expect(room.messages.length, count);
        expect(find.text('Chai break'), findsOneWidget);
        await tester.tap(find.text('Chai break'));
        await tester.pumpAndSettle();
        expect(room.messages.last.text, '☕');
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('$experience typing updates send art only at readiness edges', (
      tester,
    ) async {
      final state = await roomHarness(tester, experience: experience);
      state.activeRoom!.playing = false;
      final editor = tester
          .widget<TextField>(find.byType(TextField))
          .controller!;
      final send = find.byTooltip('Send');
      Finder glyph(IconData icon) =>
          find.descendant(of: send, matching: find.byIcon(icon));
      editor.text = 'a';
      await tester.pumpAndSettle();
      expect(glyph(Icons.send_rounded), findsOneWidget);
      var builds = 0;
      final sendArt = tester.element(
        find.descendant(of: send, matching: find.byType(LivingChange)),
      );
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (element == sendArt) builds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      for (final text in ['ab', 'abc', 'abc ', 'abc 👋']) {
        editor.text = text;
        await tester.pump();
        editor.selection = const TextSelection.collapsed(offset: 1);
        await tester.pump();
      }
      debugOnRebuildDirtyWidget = null;
      expect(glyph(Icons.send_rounded), findsOneWidget);
      expect(
        tester.element(
          find.descendant(of: send, matching: find.byType(LivingChange)),
        ),
        same(sendArt),
      );
      debugPrint('SEND_SAMPLE $experience unchanged_icon_builds=$builds');
      editor.text = '   ';
      await tester.pumpAndSettle();
      expect(glyph(Icons.send_outlined), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(builds, 0);
    });
  }

  testWidgets('local reaction pack input and rebuild sample', (tester) async {
    final state = await roomHarness(tester);
    state.activeRoom!.playing = false;
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Reactions'));
    await tester.pumpAndSettle();
    final builds = <String, int>{};
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      final name = element.widget.runtimeType.toString();
      builds.update(name, (count) => count + 1, ifAbsent: () => 1);
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    final samples = <int>[];
    for (final pack in ['Cinema', 'Desi', 'Afterglow', 'Chaos', 'Stickers']) {
      await tester.ensureVisible(find.text(pack));
      await tester.pumpAndSettle();
      final watch = Stopwatch()..start();
      await tester.tap(find.text(pack));
      await tester.pump();
      samples.add(watch.elapsedMicroseconds);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    debugOnRebuildDirtyWidget = null;
    expect(builds['_PrismPackTab'], 10);
    expect(builds['TextButton'] ?? 0, 0);
    expect(builds['_ReactionPicker'] ?? 0, 0);
    expect(builds['ChatPanel'] ?? 0, 0);
    expect(builds['PrismCinema'] ?? 0, 0);
    var facePaints = 0;
    debugOnProfilePaint = (renderObject) {
      if (renderObject is RenderCustomPaint &&
          renderObject.painter.runtimeType.toString() == '_FacePainter') {
        facePaints++;
      }
    };
    addTearDown(() => debugOnProfilePaint = null);
    final press = await tester.startGesture(tester.getCenter(find.text('LOL')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    await press.cancel();
    await tester.pumpAndSettle();
    debugOnProfilePaint = null;
    expect(facePaints, 0);
    debugPrint(
      'REACTION_SAMPLE input_to_debug_pump_us=$samples picker_builds=${builds['_ReactionPicker'] ?? 0} total_builds=${builds.values.fold(0, (total, count) => total + count)} header_text_builds=${builds['Text'] ?? 0} press_face_paints=$facePaints',
    );
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(ChatPanel), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
