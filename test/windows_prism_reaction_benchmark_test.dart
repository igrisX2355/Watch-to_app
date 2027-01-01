import 'support/windows_prism_fonts.dart';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/widgets/chat_panel.dart';

import 'windows_prism_room_test.dart' show roomHarness;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadWindowsPrismFonts);
  windowsPrismTestWidgets('local reaction pack input and rebuild sample', (
    tester,
  ) async {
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
    expect(builds.values.fold<int>(0, (sum, count) => sum + count), lessThanOrEqualTo(1000));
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
