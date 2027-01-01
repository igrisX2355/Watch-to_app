import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/app.dart';
import 'package:watchto/models/models.dart'
    show ChatMessage, VideoItem, VoiceState;
import 'package:watchto/screens/app_shell.dart';
import 'package:watchto/screens/room_screen.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/prism_cinema.dart';
import 'package:watchto/soul_night/prism_widgets.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/widgets/chat_panel.dart';

import 'support/windows_prism_fonts.dart';
import 'windows_prism_room_test.dart' show roomHarness;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadWindowsPrismFonts);
  windowsPrismTestWidgets(
    'room notifications skip the covered shell and refresh on return',
    (tester) async {
      SharedPreferences.setMockInitialValues({'displayName': 'Mira'});
      await tester.pumpWidget(const WatchtoApp());
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final context = tester.element(find.byType(AppShell));
      final state = AppScope.read(context);
      state.appearance.update(
        experience: UiExperience.prismGlass,
        prismMotion: SoulMotion.reduced,
      );
      final room = MockService().featuredRoom()..playing = false;
      state.openRoom(room);
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const RoomScreen()));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byType(AppShell), findsNothing);
      var shellBuilds = 0;
      var rootBuilds = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget is AppShell) shellBuilds++;
        if (element.widget.runtimeType.toString() == '_RootView') rootBuilds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      state.sendMessage('hello');
      await tester.pump();
      await state.toggleReaction(room.messages.last, '🚀');
      await tester.pump();
      final coveredBuilds = shellBuilds;
      final coveredRootBuilds = rootBuilds;
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      debugOnRebuildDirtyWidget = null;
      expect(find.byType(AppShell), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(coveredBuilds, 0);
      expect(coveredRootBuilds, 0);
      expect(rootBuilds, greaterThan(coveredRootBuilds));
    },
  );

  for (final theme in [UiExperience.prismGlass, UiExperience.nightscape]) {
    windowsPrismTestWidgets(
      '$theme wide speaker status ignores reactions but follows voice',
      (tester) async {
        final state = await roomHarness(
          tester,
          width: 1100,
          experience: theme,
          still: true,
        );
        final room = state.activeRoom!..playing = false;
        for (final person in room.participants) {
          person.speaking = false;
        }
        room.allowVoice = true;
        state.sendMessage('wide');
        await tester.pumpAndSettle();
        expect(find.textContaining('together · Paused'), findsOneWidget);
        var builds = 0;
        debugOnRebuildDirtyWidget = (element, _) {
          if (element.widget.runtimeType.toString() == '_PrismRoomStatus') {
            builds++;
          }
        };
        addTearDown(() => debugOnRebuildDirtyWidget = null);
        await state.toggleReaction(room.messages.last, '🚀');
        await tester.pump();
        final unrelated = builds;
        final speaker = room.participants.first
          ..online = true
          ..blocked = false
          ..voiceState = VoiceState.live
          ..speaking = true;
        state.setPlayerVolume(.48);
        await tester.pump();
        expect(find.text('${speaker.name} is speaking'), findsOneWidget);
        expect(unrelated, 0);
        debugOnRebuildDirtyWidget = null;
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
    windowsPrismTestWidgets('$theme menu transitions retain the animated room scenery', (
      tester,
    ) async {
      final state = await roomHarness(tester, experience: theme);
      state.activeRoom!.playing = false;
      final scene = theme == UiExperience.nightscape
          ? '_WorldPainter'
          : '_Environment';
      var paints = 0;
      debugOnProfilePaint = (renderObject) {
        if (renderObject is RenderCustomPaint &&
            renderObject.painter.runtimeType.toString() == scene) {
          paints++;
        }
      };
      addTearDown(() => debugOnProfilePaint = null);
      Future<void> advance() async {
        for (var frame = 0; frame < 12; frame++) {
          await tester.pump(const Duration(milliseconds: 24));
        }
      }

      await advance();
      expect(paints, greaterThan(0));
      for (final button in ['More', 'Reactions']) {
        await tester.tap(find.byTooltip(button));
        await tester.pump();
        final scenery = find.byWidgetPredicate((widget) =>
            widget is SnapshotWidget && widget.key is ValueKey<(bool, bool)>);
        final backdrop = find.ancestor(
          of: find.byType(PrismCinema),
          matching: scenery,
        );
        expect(backdrop, findsNothing);
        final cache = tester
            .widgetList<SnapshotWidget>(scenery)
            .single
            .controller;
        expect(cache.allowSnapshotting, isTrue);
        paints = 0;
        await advance();
        expect(paints, 0, reason: 'Covered by $button');
        await tester.binding.handlePopRoute();
        await advance();
        expect(cache.allowSnapshotting, isFalse);
        expect(paints, greaterThan(0));
        await tester.pump(const Duration(seconds: 1));
      }
      debugOnProfilePaint = null;
      await tester.pumpWidget(const SizedBox.shrink());
    });
    windowsPrismTestWidgets(
      '$theme an open picker follows acknowledgement without rebuilding for unrelated traffic',
      (tester) async {
        final state = await roomHarness(tester, experience: theme, still: true);
        final room = state.activeRoom!..playing = false;
        ChatMessage target(String id) => ChatMessage(
          id: id,
          authorId: 'you',
          authorName: 'Me',
          avatarSeed: 'me',
          text: 'Target',
          time: DateTime(2026),
          isOwn: true,
        );
        final pending = target('pending-123');
        room.messages.add(pending);
        state.renameRoom('Target room');
        await tester.pumpAndSettle();
        final choice = showReactions(
          tester.element(find.byType(ChatPanel)),
          target: pending,
        );
        await tester.pumpAndSettle();
        var builds = 0;
        debugOnRebuildDirtyWidget = (element, _) {
          if (element.widget.runtimeType.toString() == '_ReactionPicker') {
            builds++;
          }
        };
        addTearDown(() => debugOnRebuildDirtyWidget = null);
        state.sendMessage('Another message');
        await tester.pump();
        expect(builds, 0);
        final stored = target('123');
        room.messages[room.messages.indexOf(pending)] = stored;
        state.setPlayerVolume(.44);
        await tester.pump();
        expect(builds, 1);
        debugOnRebuildDirtyWidget = null;
        await tester.tap(find.text('LOL'));
        await tester.pumpAndSettle();
        expect(await choice, isTrue);
        expect(stored.reactions.keys, ['😂']);
        expect(pending.reactions, isEmpty);
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
    windowsPrismTestWidgets('$theme visited people and voice tabs stay idle on reactions', (
      tester,
    ) async {
      final state = await roomHarness(tester, experience: theme, still: true);
      final room = state.activeRoom!..playing = false;
      state.sendMessage('Visited tabs');
      final message = room.messages.last;
      Future<void> select(String label) async {
        final tab = find.descendant(
          of: find.byType(PrismAction),
          matching: find.text(label),
        );
        await tester.ensureVisible(tab);
        await tester.tap(tab);
        await tester.pumpAndSettle();
      }

      await select('People');
      await select('Voice');
      await select('Chat');
      final builds = <String>{};
      debugOnRebuildDirtyWidget = (element, _) =>
          builds.add(element.widget.runtimeType.toString());
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      for (var tap = 0; tap < 3; tap++) {
        await state.toggleReaction(message, '🚀');
        await tester.pump();
      }
      debugOnRebuildDirtyWidget = null;
      expect(find.textContaining('🚀'), findsWidgets);
      await select('Voice');
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(
        builds.intersection({
          'VoicePanel',
          'PeoplePanel',
          '_ParticipantRow',
          'CinemaPlayer',
        }),
        isEmpty,
      );
    });

    windowsPrismTestWidgets('$theme open queue tracks replacements in the middle', (
      tester,
    ) async {
      final state = await roomHarness(tester, experience: theme, still: true);
      final room = state.activeRoom!
        ..hostId = state.user!.id
        ..playing = false;
      VideoItem video(String title) => VideoItem(
        id: title,
        title: title,
        channel: 'Channel',
        durationSec: 30,
        posterSeed: title,
      );
      room.queue.clear();
      for (final title in ['First', 'Second', 'Third']) {
        state.enqueueVideo(video(title));
      }
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Queue').last);
      await tester.pumpAndSettle();
      expect(find.text('Second'), findsOneWidget);
      state.removeQueuedVideo(room.queue[1]);
      state.enqueueVideo(video('Updated'));
      state.enqueueVideo(room.queue[2], next: true);
      state.enqueueVideo(room.queue[1], next: true);
      await tester.pumpAndSettle();
      expect(room.queue.map((item) => item.title), [
        'First',
        'Updated',
        'Third',
      ]);
      expect(find.text('Updated'), findsOneWidget);
      expect(find.text('Second'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    windowsPrismTestWidgets('$theme existing reaction responds on pointer up', (
      tester,
    ) async {
      final state = await roomHarness(tester, experience: theme);
      final room = state.activeRoom!..playing = false;
      state.sendMessage('Tap once');
      final target = room.messages.last;
      await state.toggleReaction(target, '🚀');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      final button = find.descendant(
        of: find.byType(ChatPanel),
        matching: find.byType(TextButton),
      );
      await tester.tap(button);
      await tester.pump();
      expect(target.reactions, isEmpty);
      await tester.tap(find.text('Tap once'));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.text('Tap once'));
      await tester.pump();
      expect(target.reactions.keys, ['💜']);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    windowsPrismTestWidgets('$theme sticker keyboard choice works with motion reduced', (
      tester,
    ) async {
      final state = await roomHarness(tester, experience: theme, still: true);
      final room = state.activeRoom!..playing = false;
      await tester.tap(find.byTooltip('Reactions'));
      await tester.pumpAndSettle();
      Focus.of(tester.element(find.text('LOL'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(room.messages.last.text, '😂');
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox.shrink());
    });
    windowsPrismTestWidgets('$theme settings ignore reactions but follow controls', (
      tester,
    ) async {
      final state = await roomHarness(tester, experience: theme);
      final room = state.activeRoom!
        ..hostId = state.user!.id
        ..playing = false;
      state.sendMessage('Settings test');
      await tester.pump();
      final target = room.messages.last;
      for (final entry in ['Player settings', 'Room settings']) {
        await tester.tap(find.byTooltip('More'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(entry));
        await tester.pumpAndSettle();
        final builds = <String>[];
        debugOnRebuildDirtyWidget = (element, _) {
          final name = element.widget.runtimeType.toString();
          if (name.endsWith('SettingsSheet')) builds.add(name);
        };
        addTearDown(() => debugOnRebuildDirtyWidget = null);
        await state.toggleReaction(target, '🚀');
        await tester.pump();
        expect(builds, isEmpty);
        if (entry == 'Player settings') {
          state.setPlayerVolume(.48);
        } else {
          state.setRoomLocked(!room.locked);
        }
        await tester.pump();
        expect(builds, hasLength(1));
        debugOnRebuildDirtyWidget = null;
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
      }
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox.shrink());
    });
    windowsPrismTestWidgets('$theme reaction, menu and player invalidation', (
      tester,
    ) async {
      final state = await roomHarness(tester, experience: theme);
      state.activeRoom!.playing = false;
      await tester.pump();
      state.sendMessage('reaction target');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      final message = state.activeRoom!.messages.last;
      final counts = <String, int>{};
      debugOnRebuildDirtyWidget = (element, _) {
        final name = element.widget.runtimeType.toString();
        counts[name] = (counts[name] ?? 0) + 1;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      Map<String, int> sample(String action) {
        final snapshot = Map.of(counts)
          ..removeWhere(
            (name, _) => !const {
              'PrismCinema',
              'CinemaPlayer',
              'RoomVideoSurface',
              'DesktopSurface',
              'ChatPanel',
              '_MessageRow',
              'LivingControl',
              '_ReactionPicker',
            }.contains(name),
          );
        debugPrint(
          '$action total=${counts.values.fold(0, (sum, count) => sum + count)} $snapshot',
        );
        counts.clear();
        return snapshot;
      }

      await state.toggleReaction(message, '🚀');
      await tester.pump();
      final reaction = sample('reaction');
      expect(find.textContaining('🚀'), findsWidgets);
      await tester.tap(find.byTooltip('More'));
      await tester.pump();
      final menu = sample('menu');
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Player settings'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final dismiss = sample('dismiss');
      await tester.tap(find.byTooltip('Reactions'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final picker = sample('picker');
      expect(picker['_ReactionPicker'], 1);
      picker.remove('_ReactionPicker');
      state.sendMessage('incoming while open');
      await tester.pump();
      final incoming = sample('incoming');
      await tester.pump(const Duration(seconds: 3));
      debugOnRebuildDirtyWidget = null;
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(ChatPanel), findsOneWidget);
      expect(find.text('incoming while open'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(reaction['ChatPanel'], isNull);
      expect(reaction['_MessageRow'], isNull);
      expect(menu['LivingControl'] ?? 0, lessThanOrEqualTo(7));
      expect(menu['ChatPanel'], isNull);
      expect(incoming['_MessageRow'], 1);
      for (final batch in [reaction, menu, dismiss, picker, incoming]) {
        for (final name in [
          'PrismCinema',
          'RoomVideoSurface',
          'DesktopSurface',
          'CinemaPlayer',
          '_ReactionPicker',
        ]) {
          expect(batch[name] ?? 0, 0, reason: '$name in $batch');
        }
      }
    });
    windowsPrismTestWidgets('$theme updates player on seek, volume and play', (
      tester,
    ) async {
      final state = await roomHarness(tester, experience: theme);
      final room = state.activeRoom!
        ..hostId = state.user!.id
        ..playing = false;
      state.seekTo(2);
      await tester.pump();
      final builds = <String>{};
      debugOnRebuildDirtyWidget = (element, _) =>
          builds.add(element.widget.runtimeType.toString());
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      state.seekTo(14);
      await tester.pump();
      expect(room.positionSec, 14);
      expect(builds, contains('DesktopSurface'));
      expect(builds, contains('CinemaPlayer'));
      expect(builds, isNot(contains('ChatPanel')));
      builds.clear();
      state.setPlayerVolume(.32);
      await tester.pump();
      expect(builds, contains('DesktopSurface'));
      builds.clear();
      state.togglePlayback();
      await tester.pump();
      expect(builds, containsAll(['DesktopSurface', 'CinemaPlayer']));
      debugOnRebuildDirtyWidget = null;
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
