import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/services/stream_resolver.dart';
import 'package:watchto/theme/app_theme.dart';
import 'package:watchto/screens/room_screen.dart';
import 'package:watchto/widgets/room_video_surface.dart';
import 'package:watchto/widgets/reaction_picker.dart';
import 'package:watchto/screens/create_room_screen.dart';

void main() {
  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  testWidgets('fullscreen follows first play and respects exit until next video', (tester) async {
    SharedPreferences.setMockInitialValues({});
    phone(tester);
    final state = AppState()..setDisplayName('Meera');
    addTearDown(state.dispose);
    state.watchAlone(VideoItem.fromMap({'id': 'first', 'durationSec': 163}));
    final room = state.activeRoom!;
    room.playing = false;
    await tester.pumpWidget(AppScope(state: state,
      child: MaterialApp(theme: AppTheme.dark(), home: const RoomScreen())));
    final surface = find.byType(RoomVideoSurface);
    final original = tester.state(surface);
    expect(tester.widget<RoomVideoSurface>(surface).fit, BoxFit.contain);
    state.togglePlayback();
    await tester.pump();
    expect(tester.getSize(surface), const Size(390, 844));
    expect(tester.widget<RoomVideoSurface>(surface).fit, BoxFit.contain);
    final revision = state.sourceRevision;
    await tester.tap(find.byTooltip('Playback options'));
    await tester.pumpAndSettle();
    final row = find.ancestor(
      of: find.text('Force fullscreen'),
      matching: find.byType(Row),
    ).first;
    final toggle = find.descendant(of: row, matching: find.byType(Switch));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<RoomVideoSurface>(surface).fit, BoxFit.cover);
    expect(state.sourceRevision, revision);
    expect(tester.state(surface), same(original));
    final restored = AppState()..restoreProfile(await SharedPreferences.getInstance());
    addTearDown(restored.dispose);
    expect(restored.forceFullscreen, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pump();
    state.togglePlayback();
    await tester.pump();
    state.togglePlayback();
    await tester.pump();
    expect(room.playing, isTrue);
    expect(tester.widget<RoomVideoSurface>(surface).fit, BoxFit.contain);
    expect(tester.state(surface), same(original));
    state.changeVideo(VideoItem.fromMap({'id': 'second', 'durationSec': 180}), play: true);
    await tester.pump();
    expect(tester.widget<RoomVideoSurface>(surface).fit, BoxFit.cover);
  });

  testWidgets('blocked stream shows reason and retries at current position', (tester) async {
    phone(tester);
    final state = AppState()..setDisplayName('Meera');
    addTearDown(state.dispose);
    state.watchAlone(VideoItem.fromMap({'id': 'f-9IaGAlgEA', 'durationSec': 163}));
    final room = state.activeRoom!;
    final message = StreamFailure.anonymousUnavailable.message;
    state.reportPlayback(room, position: 79, error: message);
    final revision = state.sourceRevision;
    await tester.pumpWidget(AppScope(state: state,
      child: MaterialApp(theme: AppTheme.dark(), home: const RoomScreen())));
    final error = find.textContaining(message);
    expect(error, findsOneWidget);
    expect(state.sourceRevision, revision);
    expect(room.playing, isFalse);
    await tester.tapAt(tester.getCenter(error));
    await tester.pump();
    expect(state.sourceRevision, revision + 1);
    expect(state.playbackError, isNull);
    expect(room.positionSec, 79);
  });

  testWidgets('themed stickers work as replies and toggle as reactions', (tester) async {
    phone(tester);
    final state = AppState()..setDisplayName('Meera');
    addTearDown(state.dispose);
    state.watchAlone(MockService().trending()[1]);
    state.startWatchParty();
    state.sendMessage('First scene');
    final room = state.activeRoom!;
    final original = room.messages.last;
    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(theme: AppTheme.dark(), home: Builder(builder: (context) {
        return Scaffold(body: Column(children: [
          TextButton(onPressed: () => showReactions(context, replyTo: original), child: const Text('Sticker reply')),
          TextButton(onPressed: () => showReactions(context, target: original), child: const Text('Pick reaction')),
        ]));
      })),
    ));
    await tester.tap(find.text('Sticker reply'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Desi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chai break'));
    await tester.pumpAndSettle();
    expect(room.messages.last.text, '☕');
    expect(room.messages.last.replyTo, same(original));

    tester.view.physicalSize = const Size(640, 320);
    await tester.pumpAndSettle();
    for (final selected in [true, false]) {
      await tester.tap(find.text('Pick reaction'));
      await tester.pumpAndSettle();
      final tab = find.text('Afterglow');
      await tester.ensureVisible(tab);
      await tester.tap(tab);
      await tester.pumpAndSettle();
      final sticker = find.text('You got me');
      await tester.ensureVisible(sticker);
      await tester.tap(sticker);
      await tester.pumpAndSettle();
      expect(original.reactions.containsKey('💜'), selected);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('room renders on phone', (tester) async {
    phone(tester);
    final state = AppState();
    addTearDown(state.dispose);
    state.setDisplayName('Meera');
    state.openRoom(MockService().featuredRoom());

    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(theme: AppTheme.dark(), home: const RoomScreen()),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Chat'), findsOneWidget);
    expect(find.text('People'), findsOneWidget);
    expect(find.text('Voice'), findsOneWidget);
  });

  testWidgets('solo player promotes current playback to room without seeking', (tester) async {
    phone(tester);
    final state = AppState()..setDisplayName('Meera');
    addTearDown(state.dispose);
    final video = MockService().trending()[1];
    state.watchAlone(video);
    final room = state.activeRoom!;
    final sourceRevision = state.sourceRevision;
    room.positionSec = 321;
    await tester.pumpWidget(AppScope(state: state,
      child: MaterialApp(theme: AppTheme.dark(), home: const RoomScreen())));
    expect(state.solo, isTrue);
    expect(find.text('Chat'), findsNothing);
    await tester.tap(find.byTooltip('Forward 10s'));
    await tester.pump();
    expect(room.positionSec, 331);
    await tester.tap(find.byTooltip('Back 10s'));
    await tester.pump();
    expect(room.positionSec, 321);
    expect(find.text('Create room'), findsOneWidget);
    await tester.tap(find.text('Create room'));
    await tester.pump();
    expect(state.solo, isFalse);
    expect(state.sourceRevision, sourceRevision);
    expect(state.activeRoom, same(room));
    expect(room.positionSec, 321);
    expect(state.self!.name, 'Meera');
    expect(room.video.id, video.id);
  });

  testWidgets('desktop room promotion keeps the playing surface and layout', (tester) async {
    phone(tester);
    tester.view.physicalSize = const Size(1280, 720);
    final state = AppState()..setDisplayName('Meera');
    addTearDown(state.dispose);
    final video = VideoItem.fromMap({'id': 'abcdefghijk', 'durationSec': 240});
    state.watchAlone(video);
    await tester.pumpWidget(AppScope(state: state,
      child: MaterialApp(theme: AppTheme.dark(), home: const RoomScreen())));
    final surface = find.byType(RoomVideoSurface);
    final original = tester.state(surface);
    await tester.binding.handlePopRoute();
    await tester.pump();
    final party = Room(id: 'party', code: 'TEST', name: 'Room',
      hostId: state.user!.id, video: video, playing: true);
    state.openRoom(party, preservePlayback: true);
    await tester.pump();
    expect(tester.state(surface), same(original));
    expect(tester.widget<RoomVideoSurface>(surface).fit, BoxFit.contain);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keyboard keeps player, latest reply and composer visible', (tester) async {
    phone(tester);
    final state = AppState()..setDisplayName('Meera');
    addTearDown(state.dispose);
    state.watchAlone(MockService().trending()[1]);
    state.startWatchParty();
    state.sendMessage('First scene');
    final messages = state.activeRoom!.messages;
    await tester.pumpWidget(AppScope(state: state,
      child: MaterialApp(theme: AppTheme.dark(), home: const RoomScreen())));
    await tester.longPress(find.text('First scene'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.tap(find.text('Reply'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    tester.view.viewInsets = const FakeViewPadding(bottom: 340);
    addTearDown(tester.view.resetViewInsets);
    await tester.pump();
    expect(find.byTooltip('Cancel reply'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Loved it');
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    expect(messages.last.replyTo, same(messages.first));
    expect(tester.getBottomLeft(find.byType(TextField)).dy, lessThanOrEqualTo(504));
    expect(tester.getBottomLeft(find.text('Loved it')).dy, lessThan(504));
    expect(tester.getSize(find.byType(RoomVideoSurface)).height, greaterThan(100));
    await tester.tap(find.text('Loved it'));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(find.text('Loved it'));
    await tester.pump(const Duration(milliseconds: 80));
    expect(messages.last.reactions['💜'], contains(state.user!.id));
  });

  testWidgets('player hides, wakes without pausing and keeps surface in fullscreen', (tester) async {
    phone(tester);
    final state = AppState()..setDisplayName('Meera');
    addTearDown(state.dispose);
    final room = MockService().featuredRoom();
    state.openRoom(room);
    await tester.pumpWidget(AppScope(state: state,
      child: MaterialApp(theme: AppTheme.dark(), home: const RoomScreen())));
    final surface = find.byType(RoomVideoSurface);
    final original = tester.state(surface);
    final enter = find.byTooltip('Fullscreen');
    expect(enter, findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 250));
    expect(enter.hitTestable(), findsNothing);
    await tester.tapAt(tester.getCenter(surface));
    await tester.pump(const Duration(milliseconds: 250));
    expect(room.playing, isTrue);
    await tester.tap(enter);
    await tester.pump();
    tester.view.physicalSize = const Size(844, 390);
    await tester.pump();
    expect(tester.state(surface), same(original));
    expect(find.byTooltip('Exit fullscreen'), findsOneWidget);
    expect(find.byTooltip('Reactions'), findsOneWidget);
    expect(state.self!.name, 'Meera');
    expect(tester.widget<RoomVideoSurface>(surface).fit, BoxFit.contain);
    final before = state.self!.voiceState;
    await tester.tap(find.byKey(const ValueKey('fullscreen-mic')));
    await tester.pump();
    expect(state.self!.voiceState, isNot(before));
    state.sendMessage('Scene of the year');
    await tester.pump();
    expect(find.textContaining('Scene of the year'), findsOneWidget);
    await tester.tap(find.byTooltip('Hide flying chat'));
    await tester.pump();
    expect(find.textContaining('Scene of the year'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await tester.binding.handlePopRoute();
    tester.view.physicalSize = const Size(390, 844);
    await tester.pump();
    expect(state.activeRoom, same(room));
    expect(tester.state(surface), same(original));
    expect(find.text('Chat'), findsOneWidget);
  });

  testWidgets('create room renders on phone', (tester) async {
    phone(tester);
    final state = AppState();
    addTearDown(state.dispose);
    state.setDisplayName('Meera');

    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(theme: AppTheme.light(), home: const CreateRoomScreen()),
    ));
    await tester.pump();

    expect(find.text('Create a room'), findsOneWidget);
    expect(find.text('Create room'), findsOneWidget);
  });
}
