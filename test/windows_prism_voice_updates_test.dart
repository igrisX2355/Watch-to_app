import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/widgets/room_video_surface.dart';
import 'package:watchto/widgets/voice_panel.dart';

import 'reaction_delivery_test.dart' show ReactionApi, ReactionState;
import 'support/windows_prism_fonts.dart';
import 'windows_prism_room_independent_test.dart'
    show independentRoom, independentTab;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadWindowsPrismFonts);

  windowsPrismTestWidgets(
    'Prism meters refresh visible voice, not the room or hidden panels',
    (tester) async {
      final api = ReactionApi();
      final state = ReactionState(api);
      await independentRoom(tester, supplied: state, width: 1440);
      final room = state.activeRoom!;
      state.online = true;
      state.openRoom(room, preservePlayback: true);
      state.setConnection(ConnectionStatus.connected);
      final media = state.media
        ..room = room.id
        ..connected = true
        ..status = 'QUIC voice'
        ..routes = ['Auto', 'Headset'];
      addTearDown(() => media.room = null);
      media.changed();
      await independentTab(tester, 'Voice');
      expect(find.text('QUIC voice · 0 ms'), findsOneWidget);
      expect(find.text('Join voice'), findsOneWidget);
      var broadcasts = 0;
      state.addListener(() => broadcasts++);
      final builds = <String, int>{};
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        final name = element.widget.runtimeType.toString();
        builds.update(name, (count) => count + 1, ifAbsent: () => 1);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      for (var index = 1; index <= 4; index++) {
        media.rtt = 10 * index;
        media.levels = {room.participants.first.id: index / 4};
        media.changed();
        await tester.pump();
        expect(find.text('QUIC voice · ${media.rtt} ms'), findsOneWidget);
        expect(room.participants.first.level, index / 4);
      }
      expect(broadcasts, 0);
      expect(builds['VoicePanel'], 4);
      for (final name in [
        'RoomScreen',
        'PrismCinema',
        'DesktopSurface',
        'ChatPanel',
      ]) {
        expect(builds[name] ?? 0, 0, reason: name);
      }
      await independentTab(tester, 'People');
      builds.clear();
      media.rtt = 90;
      media.levels = {};
      media.changed();
      await tester.pump();
      expect(room.participants.first.level, 0);
      expect(builds['VoicePanel'] ?? 0, 0);
      expect(builds['PeoplePanel'] ?? 0, 0);
      debugOnRebuildDirtyWidget = null;
      await independentTab(tester, 'Voice');
      expect(find.text('QUIC voice · 90 ms'), findsOneWidget);
      final speaker = room.participants.first;
      for (final speaking in [true, false]) {
        media.changed();
        api.events.add({
          'type': 'voice_state_changed',
          'data': {
            'identity_id': speaker.id,
            'muted': !speaking,
            'speaking': speaking,
          },
        });
        media.changed();
        await tester.pump();
        expect(speaker.speaking, speaking);
        expect(
          find.text('${speaker.name} is speaking'),
          speaking ? findsOneWidget : findsNothing,
        );
      }
      media.route = 'Headset';
      media.input = 'Desk mic';
      media.output = 'Desk speakers';
      media.levels = {room.participants.first.id: .7};
      media.changed();
      await tester.pump();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Headset'))
            .selected,
        isTrue,
      );
      expect(find.text('Desk mic'), findsOneWidget);
      expect(find.text('Desk speakers'), findsOneWidget);
      media.publishing = true;
      media.screenStarting = true;
      media.changed();
      media.changed();
      await tester.pump();
      expect(find.text('Starting screen share…'), findsOneWidget);
      media.screenStarting = false;
      media.changed();
      await tester.pump();
      expect(find.text('Sharing your screen'), findsOneWidget);
      media.publishing = false;
      media.changed();
      await tester.pump();
      expect(find.text('Stop sharing'), findsNothing);
      expect(find.byType(VoicePanel), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      media.changed();
      expect(tester.takeException(), isNull);
    },
  );

  windowsPrismTestWidgets(
    'meter bursts cannot swallow membership, playback or source changes',
    (tester) async {
      final state = await independentRoom(tester, width: 1440);
      final room = state.activeRoom!;
      final media = state.media..room = room.id;
      addTearDown(() => media.room = null);
      await independentTab(tester, 'Voice');
      final player = tester.state(find.byType(RoomVideoSurface));
      final revision = state.sourceRevision;
      final seekRevision = state.seekRevision;
      final member = room.participants.firstWhere((person) => !person.isYou);
      final before = room.participants.length;
      var broadcasts = 0;
      state.addListener(() => broadcasts++);
      media.levels = {member.id: .3};
      media.changed();
      await state.moderate(member.id, 'remove');
      media.levels = {state.self!.id: .6};
      media.changed();
      await tester.pump();
      expect(broadcasts, 1);
      expect(room.participants.length, before - 1);
      expect(
        find.textContaining(
          'ROOM / ${(before - 1).toString().padLeft(2, '0')}',
        ),
        findsOneWidget,
      );
      expect(state.self!.level, .6);
      final replacement = MockService().catalog().firstWhere(
        (video) => video.id != room.video.id && !video.isLive,
      );
      state.changeVideo(replacement);
      media.changed();
      state.seekTo(11);
      media.changed();
      state.togglePlayback();
      media.changed();
      await tester.pump();
      expect(broadcasts, 4);
      expect(state.sourceRevision, revision + 1);
      expect(state.seekRevision, seekRevision + 1);
      expect(room.playing, isTrue);
      expect(room.positionSec, 11);
      expect(find.text(replacement.title), findsWidgets);
      expect(tester.state(find.byType(RoomVideoSurface)), same(player));
      state.togglePlayback();
      state.toggleSelfMute();
      media.changed();
      await tester.pump();
      expect(broadcasts, 6);
      expect(room.playing, isFalse);
      expect(state.self!.voiceState, VoiceState.live);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  test('Classic and Soul keep their original media notifications', () {
    final state = AppState();
    addTearDown(state.dispose);
    final room = MockService().featuredRoom();
    state.openRoom(room);
    final media = state.media..room = room.id;
    addTearDown(() => media.room = null);
    var broadcasts = 0;
    state.addListener(() => broadcasts++);
    for (final experience in [UiExperience.classic, UiExperience.soulNight]) {
      state.appearance.experience = experience;
      final before = broadcasts;
      media.changed();
      expect(broadcasts, before + 1);
    }
  });
}
