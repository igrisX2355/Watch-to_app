import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/services/desktop_player.dart';
import 'package:watchto/services/stream_resolver.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/widgets/desktop_surface.dart';

const video = VideoItem(
  id: 'abcdefghijk',
  title: 'Test',
  channel: 'Watchto',
  durationSec: 90,
  posterSeed: 'test',
  fromYouTube: true,
);

class Probe extends DesktopPlayer {
  Probe({this.openError});
  final Object? openError;
  final event = Completer<Map<String, dynamic>>();
  int? start;
  DesktopControl? control;
  int polls = 0;

  @override
  Future<void> open(
    VideoItem item,
    String quality,
    DesktopControl initial,
    int? position,
  ) async {
    start = position;
    control = initial;
    if (openError != null) throw openError!;
  }

  @override
  Future<void> update(DesktopControl next, int? seek) async {
    control = next;
    if (seek != null) start = seek;
  }

  @override
  Future<Map<String, dynamic>> poll() {
    polls++;
    return event.future;
  }

  @override
  Future<void> close() async {
    closed = true;
  }

  @override
  Widget view(BoxFit fit) => const SizedBox();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('manual quality rejects 60 fps at the wrong resolution', () async {
    final resolver = StreamResolver(
      stream: (id, {maxHeight}) async => {'quality': '1440p', 'fps': 59.94},
    );
    await expectLater(
      resolver.desktopSource(video, '2160p'),
      throwsA(StreamFailure.qualityUnavailable),
    );
    expect((await resolver.desktopSource(video, '1440p'))['fps'], 59.94);
  });

  test('simultaneous native requests share one acquisition', () async {
    var calls = 0;
    final resolver = StreamResolver(
      stream: (id, {maxHeight}) async {
        calls++;
        return {'id': id, 'quality': '720p'};
      },
    );
    await Future.wait([
      resolver.desktopSource(video, 'Auto'),
      resolver.desktopSource(video, 'Auto'),
    ]);
    expect(calls, 1);
  });

  testWidgets(
    'renderer attachment failure recovers once and layout changes keep the session',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      nativePlayback = true;
      addTearDown(() => nativePlayback = false);
      final state = AppState();
      final room = Room(
        id: 'room',
        code: 'code',
        name: 'Test',
        hostId: 'host',
        video: video,
        positionMs: 12500,
        playing: false,
      );
      state.openRoom(room, solo: true);
      final modes = <String>[];
      final native = Probe(openError: PlatformException(code: 'renderer'));
      final fallback = Probe();
      Widget surface(BoxFit fit) => AppScope(
        state: state,
        child: DesktopSurface(
          room: room,
          fit: fit,
          create: (mode) {
            modes.add(mode);
            return mode == 'auto' ? native : fallback;
          },
        ),
      );
      await tester.pumpWidget(surface(BoxFit.contain));
      await tester.pump();
      expect(modes, ['auto', 'software']);
      expect(native.closed, isTrue);
      expect(fallback.start, 12500);
      expect(fallback.control?.playing, isFalse);
      await tester.pumpWidget(surface(BoxFit.cover));
      expect(fallback.closed, isFalse);
      fallback.event.complete({'error': 'DECODER'});
      await tester.pump();
      expect(modes, ['auto', 'software']);
      expect(state.playbackError, desktopError('DECODER'));
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('explicit playback denial does not retry or switch decoders', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    nativePlayback = true;
    addTearDown(() => nativePlayback = false);
    final state = AppState();
    final room = Room(
      id: 'room',
      code: 'code',
      name: 'Test',
      hostId: 'host',
      video: video,
      playing: true,
    );
    state.openRoom(room, solo: true);
    final modes = <String>[];
    final native = Probe();
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: DesktopSurface(
          room: room,
          fit: BoxFit.contain,
          create: (mode) {
            modes.add(mode);
            return native;
          },
        ),
      ),
    );
    await tester.pump();
    native.event.complete({'error': 'DENIED'});
    await tester.pump();
    expect(modes, ['auto']);
    expect(state.playbackError, desktopError('DENIED'));
    expect(native.closed, isTrue);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets(
    'compatibility switch releases native, ignores late denial and keeps position and commands',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      nativePlayback = true;
      addTearDown(() => nativePlayback = false);
      final state = AppState();
      final room = Room(
        id: 'room',
        code: 'code',
        name: 'Test',
        hostId: 'host',
        video: video,
        positionMs: 12750,
        playing: true,
      );
      state.openRoom(room, solo: true);
      final native = Probe();
      final fallback = Probe();
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: DesktopSurface(
            room: room,
            fit: BoxFit.contain,
            create: (mode) => mode == 'software' ? fallback : native,
          ),
        ),
      );
      await tester.pump();
      expect(native.polls, 1);
      state.setAcceleration('software');
      await tester.pump();
      expect(native.closed, isTrue);
      expect(fallback.start, 12750);
      native.event.complete({'error': 'DENIED'});
      fallback.event.complete({
        'ready': true,
        'position': 13000,
        'duration': 90000,
        'playing': true,
        'percent': 100,
        'buffered': 41000,
        'revision': 0,
      });
      await tester.pump();
      expect(state.playbackError, isNull);
      expect(state.bufferedUntilSec, 41);
      expect(room.positionMs, 13000);
      room.positionMs = 20000;
      room.playing = false;
      state.seekRevision++;
      await tester.pump(const Duration(milliseconds: 200));
      expect(fallback.start, 20000);
      expect(fallback.control?.playing, isFalse);
      expect(room.positionMs, 20000);
      await tester.pumpWidget(const SizedBox());
      expect(fallback.closed, isTrue);
      state.dispose();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
