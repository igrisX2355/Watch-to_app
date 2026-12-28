import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/services/framework_client.dart';
import 'package:watchto/services/room_clock.dart';

void main() {
  test('late joins follow the server speed only after the scheduled start', () {
    const snapshot = PlaybackState(
      videoId: 'abcdefghijk',
      positionMs: 10750,
      playing: true,
      pausedForPeer: false,
      revision: 7,
      serverTimeMs: 1000,
      executeAtMs: 1300,
      mediaGeneration: 3,
      rate: 1.5,
    );
    expect(snapshot.positionAt(null), 10750);
    expect(snapshot.positionAt(1200), 10750);
    expect(snapshot.positionAt(1800), 11500);
  });

  test(
    'clock filters slow responses, expires samples and resets between rooms',
    () {
      final clock = RoomClock();
      clock.sample(0, 2500, 3000);
      expect(clock.serverNow, isNull);
      clock.sample(0, 20, 1010);
      clock.sample(100, 600, 9000);
      expect(clock.serverNow! - clock.now, closeTo(1000, 2));
      for (var sample = 0; sample < 8; sample++) {
        clock.sample(1000, 1100, 3050);
      }
      expect(clock.serverNow! - clock.now, closeTo(2000, 2));
      clock.reset();
      expect(clock.serverNow, isNull);
    },
  );

  test('correction is gradual in both directions and never doubles speed', () {
    for (final sign in [-1, 1]) {
      expect(driftCorrection(sign * 250, playing: true), (
        seek: false,
        factor: 1.0,
      ));
      expect(driftCorrection(sign * 251, playing: true).factor, 1 + sign * .05);
      expect(driftCorrection(sign * 1200, playing: true).seek, isFalse);
      expect(driftCorrection(sign * 1201, playing: true).seek, isTrue);
      expect(driftCorrection(sign * 251, playing: false).seek, isTrue);
    }
  });
}
