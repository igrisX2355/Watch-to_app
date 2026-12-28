import 'dart:async';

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

  test('official input and warming do not use native acquisition', () async {
    var calls = 0;
    final resolver = StreamResolver(
      stream: (id, {maxHeight}) async {
        calls++;
        throw StateError('VERIFICATION_REQUIRED');
      },
    )..officialPlayer = true;
    expect((await resolver.parse(video.id))?.id, video.id);
    await resolver.warm(video);
    expect(calls, 0);
    expect(desktopError('YT_153'), contains('identity'));
    expect(desktopError('YT_101'), desktopError('YT_150'));
  });

  testWidgets(
    'switch releases native, ignores late denial, and keeps position, supported rates and room commands',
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
      final official = Probe();
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: DesktopSurface(
            room: room,
            fit: BoxFit.contain,
            create: (useWeb) => useWeb ? official : native,
          ),
        ),
      );
      await tester.pump();
      expect(native.polls, 1);
      state.setOfficialPlayer(true);
      await tester.pump();
      expect(native.closed, isTrue);
      expect(official.start, 12750);
      native.event.complete({'error': 'DENIED'});
      official.event.complete({
        'ready': true,
        'position': 13000,
        'duration': 90000,
        'playing': true,
        'percent': 100,
        'buffered': 41000,
        'rates': [1, 1.5],
      });
      await tester.pump();
      expect(state.playbackError, isNull);
      expect(state.desktopRates, [1, 1.5]);
      expect(state.bufferedUntilSec, 41);
      expect(room.positionMs, 13000);
      room.positionMs = 20000;
      room.playing = false;
      state.seekRevision++;
      await tester.pump(const Duration(milliseconds: 200));
      expect(official.start, 20000);
      expect(official.control?.playing, isFalse);
      await tester.pumpWidget(const SizedBox());
      expect(official.closed, isTrue);
      state.dispose();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
