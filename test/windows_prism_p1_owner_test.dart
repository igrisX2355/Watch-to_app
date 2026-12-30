import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/widgets/voice_panel.dart';

import 'support/windows_prism_fonts.dart';
import 'windows_prism_room_independent_test.dart'
    show independentRoom, independentTab;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadWindowsPrismFonts);

  test('owner P1 control changes stay on the general notification path', () {
    final state = AppState();
    addTearDown(state.dispose);
    state.appearance.experience = UiExperience.prismGlass;
    final room = MockService().featuredRoom()..playing = false;
    state.openRoom(room);
    final media = state.media..room = room.id;
    addTearDown(() => media.room = null);
    var general = 0;
    var meters = 0;
    state.addListener(() => general++);
    state.voiceMeters.addListener(() => meters++);
    final mutations = <String, VoidCallback>{
      'connected': () => media.connected = true,
      'status': () => media.status = 'Connecting voice…',
      'error': () => media.error = 'Fixture route unavailable',
      'clear error': () => media.error = null,
      'mic': () => media.mic = true,
      'speaker': () => media.speaker = false,
      'volume': () => media.volume = .25,
      'input': () => media.input = 'Fixture input',
      'output': () => media.output = 'Fixture output',
      'routes': () => media.routes = ['Auto', 'Headset'],
      'route': () => media.route = 'Headset',
      'publishing': () => media.publishing = true,
      'viewing': () => media.viewing = true,
      'starting': () => media.screenStarting = true,
      'paused': () => media.screenPaused = true,
      'screen error': () => media.screenError = 'Fixture capture unavailable',
      'clear screen error': () => media.screenError = null,
      'stop publishing': () => media.publishing = false,
      'stop viewing': () => media.viewing = false,
    };
    for (final entry in mutations.entries) {
      final beforeGeneral = general;
      final beforeMeters = meters;
      entry.value();
      media.levels = {room.participants.first.id: .75};
      media.changed();
      expect(general, beforeGeneral + 1, reason: entry.key);
      expect(meters, beforeMeters, reason: entry.key);
      expect(room.participants.first.level, .75, reason: entry.key);
      media.rtt++;
      media.levels = {};
      media.changed();
      expect(general, beforeGeneral + 1, reason: '${entry.key} then meter');
      expect(meters, beforeMeters + 1, reason: entry.key);
      expect(room.participants.first.level, 0, reason: entry.key);
    }
    final beforeGeneral = general;
    final beforeMeters = meters;
    media.setVolume(.5);
    media.changed();
    state.setConnection(ConnectionStatus.reconnecting);
    media.setVolume(.25);
    media.changed();
    expect(general, beforeGeneral + 3);
    expect(meters, beforeMeters + 2);
    expect(media.volume, .25);
  });

  test(
    'owner P1 room replacement and legacy alternation keep fresh dispatch',
    () {
      final state = AppState();
      addTearDown(state.dispose);
      final first = MockService().featuredRoom()..playing = false;
      final second = MockService().featuredRoom()..playing = false;
      state.appearance.experience = UiExperience.prismGlass;
      state.openRoom(first);
      final media = state.media..room = first.id;
      addTearDown(() => media.room = null);
      var general = 0;
      var meters = 0;
      state.addListener(() => general++);
      state.voiceMeters.addListener(() => meters++);
      for (final experience in [
        UiExperience.prismGlass,
        UiExperience.classic,
        UiExperience.prismGlass,
        UiExperience.soulNight,
        UiExperience.prismGlass,
      ]) {
        state.appearance.experience = experience;
        final beforeGeneral = general;
        final beforeMeters = meters;
        media.levels = {first.participants.first.id: .5};
        media.changed();
        expect(
          general,
          beforeGeneral + (experience == UiExperience.prismGlass ? 0 : 1),
        );
        expect(
          meters,
          beforeMeters + (experience == UiExperience.prismGlass ? 1 : 0),
        );
      }
      media.status = 'Reopened room';
      state.openRoom(second);
      media.room = second.id;
      final beforeGeneral = general;
      final beforeMeters = meters;
      final oldLevel = first.participants.first.level;
      media.levels = {second.participants.first.id: .125};
      media.changed();
      expect(general, beforeGeneral);
      expect(meters, beforeMeters + 1);
      expect(second.participants.first.level, .125);
      expect(first.participants.first.level, oldLevel);
      media.room = null;
      media.changed();
      expect(general, beforeGeneral);
      expect(meters, beforeMeters + 1);
    },
  );

  windowsPrismTestWidgets(
    'owner P1 covered and inactive Voice detaches meters and catches up',
    (tester) async {
      final state = await independentRoom(tester, width: 1440);
      final media = state.media..room = state.activeRoom!.id;
      addTearDown(() => media.room = null);
      await independentTab(tester, 'Voice');
      final voice = tester.state(find.byType(VoicePanel));
      var builds = 0;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (element.widget is VoicePanel) builds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      await independentTab(tester, 'Queue');
      expect(
        TickerMode.valuesOf(
          tester.element(find.byType(VoicePanel, skipOffstage: false)),
        ).enabled,
        isFalse,
      );
      builds = 0;
      media.levels = {state.activeRoom!.participants.first.id: .8};
      media.changed();
      await tester.pump();
      expect(builds, 0);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(VoicePanel)), same(voice));
      builds = 0;
      media.changed();
      await tester.pump();
      expect(builds, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      builds = 0;
      media.changed();
      await tester.pump();
      expect(builds, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      builds = 0;
      media.changed();
      await tester.pump();
      expect(builds, 1);
      debugOnRebuildDirtyWidget = null;
      await tester.pumpWidget(const SizedBox.shrink());
      media.changed();
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
