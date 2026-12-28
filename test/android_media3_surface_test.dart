import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/services/stream_resolver.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';
import 'package:watchto/widgets/cinema_player.dart';
import 'package:watchto/widgets/room_video_surface.dart';

void main() {
  testWidgets('guest keeps quality or accepts Auto for this source only', (tester) async {
    nativePlayback = true;
    final state = AppState()..setDisplayName('Guest');
    addTearDown(() {
      state.dispose();
      nativePlayback = false;
    });
    final room = Room(
      id: 'room', code: 'ROOM', name: 'Room', hostId: 'someone-else',
      video: VideoItem.fromMap({'id': 'xgSpG8UmStk', 'durationSec': 596}),
      playing: true, positionMs: 67890,
    );
    state.openRoom(room);
    state.setQuality('2160p');
    final revision = state.sourceRevision;
    state.suggestAuto(room, revision);
    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(theme: AppTheme.dark(), home: Scaffold(
        body: CinemaPlayer(room: room, fullscreen: true, barrage: false,
          onFullscreen: () {}, onBarrage: () {}, surface: const SizedBox()),
      )),
    ));
    await tester.tap(find.text('Keep'));
    state.suggestAuto(room, revision);
    await tester.pump();
    expect(find.text('Use Auto'), findsNothing);
    expect(room.quality, '2160p');
    state.setQuality('1440p');
    state.reportPlayback(room, error: 'No supported video track');
    await tester.pump();
    state.respondToAuto(room, revision, accept: true);
    expect(room.quality, '1440p');
    expect(state.isHost, isFalse);
    await tester.tap(find.text('Use Auto'));
    await tester.pump();
    expect(room.quality, 'Auto');
    expect(state.playbackError, isNull);
    expect(room.playing, isTrue);
    expect(room.positionMs, 67890);
    expect(state.sourceRevision, revision + 2);
    state.reportPlayback(room, error: 'Retry');
    await tester.pump();
    await tester.tapAt(const Offset(50, 120));
    await tester.pump();
    expect(state.playbackError, isNull);
    expect(room.playing, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('hidden controls wake above an interactive video surface', (
    tester,
  ) async {
    final state = AppState()..setDisplayName('Host');
    addTearDown(state.dispose);
    state.watchAlone(
      VideoItem.fromMap({'id': 'xgSpG8UmStk', 'durationSec': 596}),
    );
    final room = state.activeRoom!;
    var surfaceTaps = 0;
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: CinemaPlayer(
              room: room,
              fullscreen: true,
              barrage: false,
              onFullscreen: () {},
              onBarrage: () {},
              surface: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => surfaceTaps++,
              ),
            ),
          ),
        ),
      ),
    );
    final pause = find.byTooltip('Pause').hitTestable();
    state.reportPlayback(room, position: 15);
    await tester.pump();
    expect(tester.widget<Slider>(find.byType(Slider)).value, 15);
    for (final point in [const Offset(400, 300), const Offset(65, 110)]) {
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 300));
      expect(pause, findsNothing);
      final slider = tester.widget<Slider>(find.byType(Slider));
      state.reportPlayback(room, position: room.positionSec + 5);
      await tester.pump();
      expect(tester.widget<Slider>(find.byType(Slider)), same(slider));
      await tester.tapAt(point);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(surfaceTaps, 0);
      expect(pause, findsOneWidget);
      expect(
        tester.widget<Slider>(find.byType(Slider)).value,
        room.positionSec,
      );
      expect(room.playing, isTrue);
    }
    await tester.tap(pause);
    await tester.pump();
    expect(room.playing, isFalse);
  });

  testWidgets(
    'Android waits for Media3 alone and ignores obsolete load failures',
    (tester) async {
      nativePlayback = true;
      final state = AppState()..setDisplayName('Host');
      final room = Room(
        id: 'room',
        code: 'ROOM',
        name: 'Room',
        hostId: 'you',
        video: VideoItem.fromMap({'id': 'xgSpG8UmStk', 'durationSec': 596}),
        playing: true,
        positionSec: 67,
      );
      state.openRoom(room);
      addTearDown(() {
        state.dispose();
        nativePlayback = false;
      });
      final messenger = tester.binding.defaultBinaryMessenger;
      final loads = <Completer<void>>[];
      final starts = <int?>[];
      final requests = <String>[];
      late String events;
      final controls = <String>[];
      final seeks = <int>[];
      final resizeModes = <bool>[];
      final hybridFallbacks = <bool>[];
      const video = 'https://edge.googlevideo.com/videoplayback?itag=313';
      const audio = 'https://edge.googlevideo.com/videoplayback?itag=140';
      messenger.setMockMethodCallHandler(
        const MethodChannel('watchto/stream'),
        (call) async {
          requests.add(call.method);
          if (call.method != 'resolve') return null;
          return {
            'id': room.video.id,
            'streamUrl': video,
            'audioUrl': audio,
            'dashUrl': '<MPD/>',
            'qualities': ['Auto', '1440p', '2160p'],
          };
        },
      );
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method != 'create') return null;
        hybridFallbacks.add(call.arguments['hybridFallback'] == true);
        final id = call.arguments['id'];
        final channel = 'watchto/media3/$id';
        events = '$channel/events';
        messenger.setMockMethodCallHandler(
          MethodChannel('$channel/events'),
          (_) async => null,
        );
        messenger.setMockMethodCallHandler(MethodChannel(channel), (
          call,
        ) async {
          if (call.method == 'cover') {
            resizeModes.add(call.arguments as bool);
          } else if (call.method == 'load') {
            expect(
              call.arguments['maxHeight'],
              int.tryParse(room.quality.split('p').first) ?? 0,
            );
            starts.add(call.arguments['startMs'] as int?);
            expect(call.arguments['revision'], state.sourceRevision);
            expect(call.arguments['url'], video);
            expect(call.arguments['audio'], audio);
            final load = Completer<void>();
            loads.add(load);
            await load.future;
          } else {
            if (call.method == 'seek') seeks.add(call.arguments as int);
            controls.add(call.method);
          }
          return null;
        });
        return hybridFallbacks.last ? null : 1;
      });
      Future<void> showSurface(BoxFit fit) => tester.pumpWidget(
        AppScope(
          state: state,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: RoomVideoSurface(room: room, fit: fit),
          ),
        ),
      );
      await showSurface(BoxFit.cover);
      await tester.pump();
      expect(loads, hasLength(1));
      expect(controls, isNot(contains('play')));
      state.setQuality('1440p');
      await tester.pump();
      expect(loads, hasLength(2));
      loads.first.completeError(PlatformException(code: 'cancelled'));
      loads.last.complete();
      await tester.pump();
      expect(state.playbackError, isNull);
      expect(starts.last, 67000);
      expect(controls, contains('play'));
      expect(controls, isNot(contains('seek')));
      controls.clear();
      await showSurface(BoxFit.contain);
      expect(hybridFallbacks, [true]);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(2400, 1080);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pump();
      expect(
        tester.getSize(find.byType(AndroidViewSurface)),
        const Size(2400, 1080),
      );
      await showSurface(BoxFit.cover);
      await tester.pump();
      expect(hybridFallbacks, [true]);
      expect(resizeModes, [true, false, true]);
      expect(loads, hasLength(2));
      for (var index = 0; index < 10; index++) {
        state.toggleCaptions();
        await tester.pump();
      }
      expect(controls, isEmpty);
      state.setPlayerVolume(0.17);
      await tester.pump();
      expect(controls, ['volume']);
      controls.clear();
      state.setPlaybackRate(1.5);
      state.toggleLoop();
      await tester.pump();
      expect(controls, ['rate', 'repeat']);
      state.setQuality('2160p');
      await tester.pump();
      expect(loads, hasLength(3));
      loads.last.complete();
      await tester.pump();
      controls.clear();
      Future<void> report(int revision, int height, int seconds) async {
        await messenger.handlePlatformMessage(
          events,
          const StandardMethodCodec().encodeSuccessEnvelope({
            'revision': revision,
            'width': 3840,
            'height': height,
            'positionMs': seconds * 1000,
            'durationMs': 596000,
            'bufferedMs': (seconds + 20) * 1000,
            'droppedFrames': 3,
            'renderedFrames': 300,
            'codec': 'vp9',
            'fps': 59.94,
            'suggestAuto': true,
            'playing': true,
          }),
          null,
        );
        await tester.pump();
      }

      await report(state.sourceRevision, 2160, 68);
      await report(state.sourceRevision - 1, 1440, 0);
      expect(state.videoStats, (width: 3840, height: 2160, dropped: 3,
          rendered: 300, codec: 'vp9', fps: 59.94));
      expect(state.showAuto, isTrue);
      expect(room.quality, '2160p');
      expect(room.positionSec, 68);
      expect(state.bufferedUntilSec, 88);
      expect(controls, isEmpty);
      Future<void> failSegment([int status = 503]) async {
        await messenger.handlePlatformMessage(
          events,
          const StandardMethodCodec().encodeSuccessEnvelope({
            'revision': state.sourceRevision,
            'positionMs': 68750,
            'error': 'ERROR_CODE_IO_BAD_HTTP_STATUS: HTTP $status',
            'httpStatus': status,
          }),
          null,
        );
        await tester.pump();
      }

      requests.clear();
      await failSegment();
      await failSegment();
      expect(state.playbackError, isNull);
      expect(state.buffering, isTrue);
      expect(room.playing, isTrue);
      await tester.pump(const Duration(seconds: 1));
      expect(requests, ['invalidate', 'resolve']);
      expect(starts.last, 68750);
      expect(loads, hasLength(4));
      loads.last.complete();
      await tester.pump();
      expect(controls, contains('play'));
      expect(controls, isNot(contains('seek')));
      await failSegment();
      await tester.pump(const Duration(seconds: 1));
      expect(loads, hasLength(4));
      expect(state.playbackError, contains('HTTP 503'));

      state.togglePlayback();
      await tester.pump();
      loads.last.complete();
      await tester.pump();
      await failSegment(403);
      state.seekTo(145);
      state.togglePlayback();
      await tester.pump(const Duration(seconds: 1));
      expect(starts.last, 145000);
      expect(loads, hasLength(6));
      state.seekTo(146);
      controls.clear();
      loads.last.complete();
      await tester.pump();
      expect(seeks.last, 146000);
      expect(controls, contains('pause'));
      expect(controls, isNot(contains('play')));

      state.togglePlayback();
      await tester.pump();
      for (var seconds = 145; seconds <= 175; seconds++) {
        await report(state.sourceRevision, 2160, seconds);
      }
      await failSegment(0);
      expect(state.buffering, isTrue);
      state.setQuality('Auto');
      await tester.pump();
      loads.last.complete();
      await tester.pump(const Duration(seconds: 2));
      expect(loads, hasLength(7));
      expect(state.playbackError, isNull);
      await failSegment(429);
      expect(state.playbackError, contains('HTTP 429'));
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
