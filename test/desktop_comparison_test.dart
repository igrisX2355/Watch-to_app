import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
  test('desktop acquisition timeout is not a missing runtime', () async {
    final resolver = StreamResolver(
      stream: (id, {maxHeight}) async => throw TimeoutException('timeout'),
    );
    await expectLater(
      resolver.desktopSource(video, '2160p'),
      throwsA(StreamFailure.timeout),
    );
  });

  test('unknown native errors cannot expose a signed URL', () {
    expect(
      desktopError('https://example.org/?secret'),
      'Player initialization failed.',
    );
  });

  testWidgets(
    '4K sink and texture counters stay distinct across resize and detach',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      nativePlayback = true;
      addTearDown(() => nativePlayback = false);
      const channel = MethodChannel('watchto/player');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'gstOpen') return 17;
        if (call.method == 'gstStatus') {
          return [
            jsonEncode({
              'ready': true,
              'playing': true,
              'position': 1000,
              'duration': 90000,
              'buffered': 31500,
              'percent': 100,
              'width': 3840,
              'height': 2160,
              'decoder': 'vp9dec',
              'fps': 59.94,
              'first_frame_ms': 620,
              'rendered': 54,
              'dropped': 6,
              'seek_ms': 0,
              'bandwidth': 0,
            }),
            'GPU',
            'driver',
            52,
            2,
          ];
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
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
      final resolver = StreamResolver(
        stream: (id, {maxHeight}) async => {
          'streamUrl': 'https://example.org/video',
          'quality': '2160p',
        },
      );
      Widget surface(bool active) => AppScope(
        state: state,
        child: TickerMode(
          enabled: active,
          child: DesktopSurface(
            room: room,
            fit: active ? BoxFit.contain : BoxFit.cover,
            create: (mode) => GstPlayer(resolver, mode),
          ),
        ),
      );
      await tester.pumpWidget(surface(true));
      await tester.pump();
      expect(state.videoStats?.width, 3840);
      expect(state.videoStats?.rendered, 54);
      expect(state.desktopStats['Texture frames'], '52');
      expect(state.desktopStats['Presentation skips'], '2');
      final stats = state.desktopStats;
      await tester.pumpWidget(surface(false));
      await tester.pump(const Duration(milliseconds: 200));
      expect(state.desktopStats, same(stats));
      expect(calls.where((name) => name == 'gstOpen'), hasLength(1));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      expect(calls.last, 'detach');
      state.dispose();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  test('manual GPU profiles use isolated playlists without changing compatibility', () async {
    const channel = MethodChannel('watchto/player');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late Map<String, dynamic> source;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'gstOpen') return null;
      source = jsonDecode(call.arguments[0] as String) as Map<String, dynamic>;
      return 8;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const primary = {
      'codec': 'vp09.02.51.10',
      'width': 3840,
      'height': 2160,
      'fps': 59.94,
      'bitrate': 33000000,
    };
    final peer = {...primary, 'codec': 'vp09.00.51.08', 'bitrate': 28000000};
    final resolver = StreamResolver(
      stream: (id, {maxHeight}) async => {
        'streamUrl': 'https://example.org/video',
        'quality': '2160p',
        'ladder': [primary],
        'hlsMaster': '#EXTM3U\nprimary',
        'alternatives': [
          {...peer, 'hlsMaster': '#EXTM3U\npeer'},
        ],
      },
    );
    const control = (
      playing: true,
      rate: 1.0,
      baseRate: 1.0,
      volume: 1.0,
      revision: 1,
    );
    for (final mode in ['auto', 'software']) {
      final player = GstPlayer(resolver, mode);
      try {
        await player.open(video, '2160p', control, null);
        expect(jsonEncode(source), isNot(contains('#EXTM3U')));
        if (mode == 'software') {
          expect(source.containsKey('alternatives'), isFalse);
          expect(source.containsKey('ladder'), isFalse);
          continue;
        }
        expect(source['ladder'], [primary]);
        final alternate = (source['alternatives'] as List).single;
        expect(alternate['rendition'], peer);
        final first = Uri.parse(source['uri'] as String);
        final second = Uri.parse(alternate['uri'] as String);
        expect(first.host, '127.0.0.1');
        expect(second.origin, first.origin);
        expect(second.path, isNot(first.path));
        for (final (uri, name) in [(first, 'primary'), (second, 'peer')]) {
          final socket = await Socket.connect(uri.host, uri.port);
          try {
            socket.write(
              'GET ${uri.path} HTTP/1.1\r\nHost: ${uri.authority}\r\nConnection: close\r\n\r\n',
            );
            final response = await utf8.decoder.bind(socket).join();
            expect(response, endsWith('#EXTM3U\n$name'));
          } finally {
            socket.destroy();
          }
        }
      } finally {
        await player.close();
      }
    }
  });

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

  for (final reason in ['DENIED', 'TRANSPORT', 'TIMEOUT']) {
    testWidgets('$reason does not retry or switch decoders', (tester) async {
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
      native.event.complete({'error': reason});
      await tester.pump();
      expect(modes, ['auto']);
      expect(state.playbackError, desktopError(reason));
      expect(state.playbackHistory.last, 'Error: $reason');
      expect(native.closed, isTrue);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }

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
