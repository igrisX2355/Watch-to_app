import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/app.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/services/playback_source.dart';
import 'package:watchto/services/stream_resolver.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';
import 'package:watchto/utils/utils.dart';
import 'package:watchto/widgets/cinema_player.dart';
import 'package:watchto/widgets/room_settings_sheet.dart';

void main() {
  const code = '1234567890ABCDEF';
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);
  final invitePlatforms = TargetPlatformVariant({
    TargetPlatform.android,
    TargetPlatform.windows,
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = File(
      Platform.isWindows
          ? '${Platform.environment['WINDIR']}/Fonts/segoeui.ttf'
          : '/system/fonts/Roboto-Regular.ttf',
    );
    if (font.existsSync()) {
      await (FontLoader('Segoe UI')..addFont(
            Future.value(ByteData.sublistView(font.readAsBytesSync())),
          ))
          .load();
    }
  });

  testWidgets('Windows boots directly into Soul Night on first run', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const WatchtoApp());
    for (var frame = 0; frame < 2; frame++) {
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.themeMode, ThemeMode.dark);
      expect(app.darkTheme!.colorScheme, AppTheme.soulNight().colorScheme);
      await tester.pump();
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }, variant: windows);

  test('saved Classic preferences override the Windows default', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final brightness in ThemeMode.values) {
      SharedPreferences.setMockInitialValues({
        AppearanceController.preferenceKey: jsonEncode({
          'experience': 'classic',
          'brightness': brightness.name,
        }),
      });
      final controller = AppearanceController();
      addTearDown(controller.dispose);
      controller.restore(await SharedPreferences.getInstance());
      expect(controller.night, isFalse);
      expect(controller.brightness, brightness);
    }
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final android = AppearanceController();
    addTearDown(android.dispose);
    expect(android.night, isFalse);
  });

  test('Room invites accept full codes and Watchto links only', () {
    expect(parseRoomInvite(' ${code.toLowerCase()} '), code);
    expect(
      parseRoomInvite('https://watchto.app/r/$code/?ref=party#join'),
      code,
    );
    expect(parseRoomInvite('watchto.app/r/$code'), code);
    expect(parseRoomInvite('https://another.example/r/$code'), isNull);
    expect(parseRoomInvite('https://watchto.app/other/$code'), isNull);
    expect(parseRoomInvite('https://watchto.app@another.example/r/$code'), isNull);
    expect(parseRoomInvite('9F2KQM'), isNull);
  });

  testWidgets(
    'room code and link report success only after a clipboard write',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      final writes = <String>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          if (writes.length == 2) throw PlatformException(code: 'busy');
          writes.add(call.arguments['text'] as String);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.soulNight(), home: const Scaffold()),
      );
      final context = tester.element(find.byType(Scaffold));
      for (final message in [
        'Room code copied',
        'Invite link copied',
        'Could not copy invite',
      ]) {
        await copyRoomInvite(context, code, link: writes.length == 1);
        await tester.pump();
        expect(find.text(message), findsOneWidget);
        await tester.pump(const Duration(seconds: 3));
        await tester.pump();
      }
      expect(writes, [code, 'https://watchto.app/r/$code']);
    },
    variant: invitePlatforms,
  );

  test(
    'Windows distinguishes acquisition failures without exposing response data',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      for (final error in {
        'NO_FORMAT': StreamFailure.noFormats,
        'QUALITY_UNAVAILABLE': StreamFailure.qualityUnavailable,
        'LOGIN_REQUIRED': StreamFailure.restricted,
        'VERIFICATION_REQUIRED': StreamFailure.verificationRequired,
        'MISSING_AVAILABILITY': StreamFailure.unknownAvailability,
        'UNKNOWN_AVAILABILITY': StreamFailure.unknownAvailability,
        'EXTRACTOR_FAILED': StreamFailure.extractionFailed,
        'EXTRACTOR_OPTIONS': StreamFailure.runtime,
        'CERTIFICATE_FAILED': StreamFailure.certificateFailed,
        'PROTECTED_MANIFEST': StreamFailure.protectedManifest,
        'MANIFEST_GONE': StreamFailure.manifestGone,
        'UNPLAYABLE': StreamFailure.unplayable,
        'RATE_LIMITED': StreamFailure.throttled,
        'UNAVAILABLE': StreamFailure.serviceUnavailable,
        'INVALID_RESPONSE': StreamFailure.invalidPlayer,
        'NO_VARIANT': StreamFailure.invalidPlaylist,
        'NO_LIVE_MANIFEST': StreamFailure.missingLive,
        'EXPIRED': StreamFailure.expired,
      }.entries) {
        final resolver = StreamResolver(
          stream: (id, {maxHeight}) async => throw StateError(error.key),
        );
        await expectLater(resolver.parse('abcdefghijk'), throwsA(error.value));
      }
    },
  );

  test(
    'verification during transport recovery supersedes the original timeout',
    () {
      for (final failure in [
        StreamFailure.verificationRequired,
        StreamFailure.restricted,
        StreamFailure.throttled,
        StreamFailure.protectedManifest,
      ]) {
        expect(failure.duringRecovery('old timeout'), failure.message);
      }
      expect(StreamFailure.network.duringRecovery('HTTP 503'), 'HTTP 503');
    },
  );

  testWidgets(
    'verification opens only the current video on user tap without a room retry',
    (tester) async {
      const channel = MethodChannel('watchto/player');
      final calls = <MethodCall>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (calls.length > 1) throw PlatformException(code: 'browser');
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final state = AppState()..setDisplayName('Host');
      addTearDown(state.dispose);
      final room = Room(
        id: 'room',
        code: 'ROOM',
        name: 'Room',
        hostId: 'you',
        video: VideoItem.fromMap({'id': 'abcdefghijk', 'durationSec': 120}),
        playing: true,
        positionSec: 37,
      );
      state.openRoom(room);
      room.quality = '2160p';
      const reason = StreamFailure.verificationRequired;
      state.reportPlayback(room, error: reason.message, streamFailure: reason);
      final revision = state.sourceRevision;
      state.togglePlayback();
      expect(state.showAuto, isFalse);
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: AppTheme.soulNight(),
            home: Scaffold(
              body: CinemaPlayer(
                room: room,
                surface: const ColoredBox(color: Colors.black),
                fullscreen: true,
                barrage: false,
                onFullscreen: () {},
                onBarrage: () {},
              ),
            ),
          ),
        ),
      );
      expect(calls, isEmpty);
      expect(find.textContaining('Open in YouTube'), findsOneWidget);
      expect(find.textContaining('Tap to retry'), findsNothing);
      await tester.tap(find.byType(CinemaPlayer));
      await tester.pump();
      expect(calls.single.method, 'openYouTube');
      expect(calls.single.arguments, 'abcdefghijk');
      expect(state.sourceRevision, revision);
      expect(state.playbackError, reason.message);
      expect(room.positionSec, 37);
      expect(room.playing, isFalse);
      await tester.tap(find.byType(CinemaPlayer));
      await tester.pumpAndSettle();
      expect(
        find.text('Could not open YouTube in your browser.'),
        findsOneWidget,
      );
      state.changeVideo(VideoItem.fromMap({'id': 'zabcdefghij'}));
      expect(state.youtubeHandoffId, isNull);
      expect(state.playbackError, isNull);
      state.reportPlayback(room, error: 'timeout');
      await tester.pump();
      expect(find.textContaining('timeout'), findsOneWidget);
      await tester.tap(find.textContaining('Tap to retry'));
      await tester.pump();
      expect(state.playbackError, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: windows,
  );

  test(
    '59.94/60 fps VOD budgets follow bandwidth and speed, not just height',
    () {
      for (final quality in ['1080p', '1440p', '2160p']) {
        for (final fps in [59.94, 60]) {
          final source = PlaybackSource.fromMap({
            'source': 'rust-hls',
            'streamUrl': 'https://v.googlevideo.com/index.m3u8',
            'fps': fps,
            'quality': quality,
            'bitrate': 64000000,
          });
          expect(source.highFrameRate, isTrue);
          final policy = PlaybackBuffer(
            live: false,
            highRate: source.highFrameRate,
            bitrate: source.bitrate,
          );
          final start = policy.properties(1, starting: true);
          expect(start['cache-pause-wait'], '2.0');
          expect(start['demuxer-readahead-secs'], '30');
          expect(start['cache-secs'], '45');
          expect(
            int.parse(start['demuxer-max-bytes']!),
            greaterThanOrEqualTo(64000000 * 45 ~/ 8),
          );
          final fast = policy.properties(2, starting: false);
          expect(fast['demuxer-max-bytes'], '${512 << 20}');
          expect(fast['demuxer-readahead-secs'], '60');
          expect(fast['cache-pause-wait'], '6.0');
        }
      }
      const normal = PlaybackBuffer(
        live: false,
        highRate: false,
        bitrate: 64000000,
      );
      const live = PlaybackBuffer(
        live: true,
        highRate: true,
        bitrate: 64000000,
      );
      expect(
        normal.properties(1, starting: true)['demuxer-max-bytes'],
        '${96 << 20}',
      );
      expect(
        live.properties(1, starting: true)['demuxer-max-bytes'],
        '${24 << 20}',
      );
    },
  );
}
