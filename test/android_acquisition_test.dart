import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/services/framework_client.dart';
import 'package:watchto/services/stream_resolver.dart';
import 'package:watchto/state/app_state.dart';

class _DelayedGuest extends FrameworkClient {
  _DelayedGuest() : super(baseUrl: 'https://example.invalid');

  final ready = Completer<void>();

  @override
  Future<GuestIdentity> createGuest({
    required String displayName,
    required String avatar,
  }) async {
    await ready.future;
    restoreToken('test');
    return GuestIdentity(
      id: 'guest',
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
}

void main() {
  final video = VideoItem.fromMap({'id': 'zSRU1y1pn38', 'durationSec': 90});

  testWidgets('late guest identity preserves solo retry and seek', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final client = _DelayedGuest();
    final state = AppState(client: client)..setDisplayName('Viewer');
    addTearDown(state.dispose);
    state.watchAlone(video);
    final room = state.activeRoom!;
    final revision = state.sourceRevision;
    expect(state.isHost, isTrue);
    state.reportPlayback(room, error: 'Stream acquisition failed');
    client.ready.complete();
    await tester.pump();
    expect(state.identity?.id, 'guest');
    expect(state.isHost, isTrue);
    expect(state.remote, isFalse);
    expect(state.sourceRevision, revision);
    state.togglePlayback();
    expect(state.sourceRevision, revision + 1);
    expect(state.playbackError, isNull);
    expect(room.playing, isTrue);
    state.seekTo(20);
    expect(room.positionSec, 20);
  });

  for (final entry in {
    'org.schabi.newpipe.extractor.exceptions.SignInConfirmNotBotException':
        'verification',
    'java.net.SocketTimeoutException': 'too long',
    'java.net.UnknownHostException': 'DNS',
    'javax.net.ssl.SSLHandshakeException': 'secure connection',
    'org.schabi.newpipe.extractor.exceptions.ParsingException': 'parse',
    'org.schabi.newpipe.extractor.exceptions.ContentNotAvailableException':
        'unavailable',
    'java.lang.RuntimeException': 'Stream acquisition failed',
  }.entries) {
    test(
      'Android reports ${entry.key} without exposing response data',
      () async {
        const privateText = 'https://example.invalid/private?token=hidden';
        final resolver = StreamResolver(
          stream: (id, {maxHeight}) async {
            throw PlatformException(
              code: 'stream_error',
              message: privateText,
              details: '${entry.key}: $privateText',
            );
          },
        );
        final expected = throwsA(
          isA<StreamFailure>()
              .having(
                (failure) => failure.message,
                'reason',
                contains(entry.value),
              )
              .having(
                (failure) => failure.message,
                'safe text',
                isNot(contains('hidden')),
              ),
        );
        await expectLater(resolver.resolve(video, quality: 'Auto'), expected);
        await expectLater(
          resolver.parse('https://youtu.be/${video.id}'),
          expected,
        );
      },
    );
  }
}
