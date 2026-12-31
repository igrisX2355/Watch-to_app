import 'support/windows_prism_fonts.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/screens/create_room_screen.dart';
import 'package:watchto/screens/room_screen.dart';
import 'package:watchto/models/models.dart' show VideoItem, ConnectionStatus;
import 'package:watchto/services/framework_client.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/services/stream_resolver.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';

class _PlaybackState extends AppState {
  _PlaybackState({required super.client});
  @override
  final resolver = StreamResolver();
}

class _SourceServer extends FrameworkClient {
  _SourceServer() : super(baseUrl: 'https://fixture.invalid');
  final playbackRequests = <String>[];
  final events = StreamController<Map<String, dynamic>>();

  @override
  Stream<Map<String, dynamic>> watchRoom(String roomId) => events.stream;

  @override
  void dispose() {
    events.close();
    super.dispose();
  }

  @override
  Future<GuestIdentity> createGuest({
    required String displayName,
    required String avatar,
  }) async {
    restoreToken('fixture');
    return GuestIdentity(
      id: 'host',
      displayName: displayName,
      avatar: avatar,
      friendCode: 'test',
    );
  }

  @override
  Future<Map<String, dynamic>> notifications() async => {
    'room_invites': [],
    'friend_requests': [],
  };

  @override
  Future<ServerRoom> createRoom({required String name}) async => ServerRoom(
    id: name,
    invite: 'invite',
    name: name,
    hostId: 'host',
    createdAt: DateTime(2026),
    sharing: 'stopped',
  );

  @override
  Future<PlaybackState> commandPlayback(
    String roomId, {
    required String videoId,
    required int positionMs,
    required bool playing,
    required int expectedRevision,
    double rate = 1,
    bool seek = false,
  }) async {
    playbackRequests.add(videoId);
    return PlaybackState(
      videoId: videoId,
      positionMs: positionMs,
      playing: playing,
      pausedForPeer: false,
      revision: 1,
      serverTimeMs: 0,
      mediaGeneration: 3,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadWindowsPrismFonts);
  windowsPrismTestWidgets(
    'share consent waits for connection, cancellation permits switching to YouTube',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final client = _SourceServer();
      final state = _PlaybackState(client: client)..setDisplayName('Test');
      state.appearance.update(experience: UiExperience.prismGlass);
      addTearDown(state.dispose);
      final room = await state.createRoom(
        video: const VideoItem(
          id: '',
          title: 'Screen share',
          channel: '',
          durationSec: 0,
          posterSeed: 'screen',
        ),
        name: 'Screens',
        isPublic: false,
        locked: false,
        allowVoice: true,
      );
      state.openRoom(room);
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: AppearanceScope(
            appearance: state.appearance,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const RoomScreen(promptShare: true),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Share your screen?'), findsNothing);
      state.setConnection(ConnectionStatus.connected);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Share your screen?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      state.setConnection(ConnectionStatus.connected);
      await tester.pump();
      await tester.pump();
      expect(find.text('Share your screen?'), findsNothing);
      expect(find.text('Choose YouTube video'), findsOneWidget);
      expect(state.media.publishing, isFalse);
      expect(client.playbackRequests, isEmpty);
      await tester.pumpWidget(const SizedBox());
      state.changeVideo(
        const VideoItem(
          id: 'abcdefghijk',
          title: 'Film',
          channel: 'Test',
          durationSec: 42,
          posterSeed: 'poster',
          fromYouTube: true,
        ),
        play: true,
      );
      expect(state.buffering, isTrue);
      await tester.pump();
      expect(client.playbackRequests, ['abcdefghijk']);
    },
  );

  windowsPrismTestWidgets(
    'share creation does not send a fake video; video creation still syncs once',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final client = _SourceServer();
      final state = AppState(client: client)..setDisplayName('Test');
      addTearDown(state.dispose);
      Future<void> create(VideoItem video) async {
        final room = await state.createRoom(
          video: video,
          name: video.title,
          isPublic: false,
          locked: false,
          allowVoice: true,
        );
        expect(room.video.id, video.id);
        if (video.id.isNotEmpty) expect(room.mediaGeneration, 3);
      }

      await create(
        const VideoItem(
          id: '',
          title: 'Share',
          channel: '',
          durationSec: 0,
          posterSeed: 'screen',
        ),
      );
      expect(client.playbackRequests, isEmpty);
      final video = MockService().trending().first;
      await create(video);
      expect(client.playbackRequests, [video.id]);
    },
  );
  for (final theme in UiExperience.values) {
    windowsPrismTestWidgets(
      '${theme.name} create room switches source without playback',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final state = AppState()..setDisplayName('Test');
        addTearDown(state.dispose);
        state.appearance.update(experience: theme);
        final video = MockService().trending().first;
        final revision = state.sourceRevision;
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 900);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          AppScope(
            state: state,
            child: AppearanceScope(
              appearance: state.appearance,
              child: MaterialApp(
                theme: AppTheme.light(),
                home: CreateRoomScreen(initialVideo: video),
              ),
            ),
          ),
        );
        Future<void> settle() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
          await tester.pump(const Duration(milliseconds: 200));
        }

        await settle();
        Future<void> tap(String label) async {
          final target = find.text(label).first;
          if (target.hitTestable().evaluate().isEmpty) {
            await tester.ensureVisible(target);
          }
          await settle();
          await tester.tap(target);
          await settle();
        }

        await tap('Share screen');
        expect(find.text('Detect video'), findsNothing);
        await tap('YouTube');
        await tap('Search YouTube');
        expect(find.text('Select'), findsOneWidget);
        expect(find.byTooltip('Video options'), findsNothing);
        await tester.binding.handlePopRoute();
        await settle();
        expect(find.text('Detect video'), findsOneWidget);
        await tap('Search YouTube');
        final choice = MockService().trending()[1];
        await tap(choice.title);
        expect(find.text('Select'), findsNothing);
        expect(find.text(choice.title), findsWidgets);
        expect(state.sourceRevision, revision);
        expect(state.activeRoom, isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
