import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:watchto/services/media_range_proxy.dart';
import 'package:watchto/services/playback_source.dart';

class _ProbePlayer extends NativePlayer {
  _ProbePlayer() : super(configuration: const PlayerConfiguration(vo: 'null'));

  bool stallEdl = false;

  @override
  Future<void> command(
    List<String> command, {
    bool waitForInitialization = true,
  }) async {
    if (stallEdl &&
        command.first == 'loadfile' &&
        command[1].startsWith('edl://')) {
      return;
    }
    await super.command(command, waitForInitialization: waitForInitialization);
  }

  void reportProbeError() =>
      errorController.add('Recoverable libmpv probe error');
}

void main() {
  final library = Platform.environment['WATCHTO_TEST_MPV'];
  test('bundled libmpv opens proxied 2160p60 video and audio', () async {
    MediaKit.ensureInitialized(libmpv: library);
    final native = _ProbePlayer();
    final player = Player(platformPlayer: native);
    addTearDown(() => PlaybackSource.dispose(player));
    await PlaybackSource.initialize(player);
    await native.setProperty('ao', 'null');
    if (!Platform.isWindows) await native.setProperty('hwdec', 'no');
    await native.setProperty('vid', 'auto');

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final tracks = {
      '/video': await File('test/fixtures/blank-2160p.webm').readAsBytes(),
      '/audio': await File('test/fixtures/silence.m4a').readAsBytes(),
    };
    final requested = <String>{};
    server.listen((request) async {
      if (request.uri.path == '/denied') {
        request.response.statusCode = HttpStatus.forbidden;
        await request.response.close();
        return;
      }
      if (requested.isEmpty) {
        native.reportProbeError();
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      requested.add(request.uri.path);
      final data = tracks[request.uri.path]!;
      final range = request.headers.value('range')!.substring(6).split('-');
      final start = int.parse(range.first);
      final end = min(int.parse(range.last), data.length - 1);
      final response = request.response;
      response.statusCode = 206;
      response.headers.contentType = ContentType.binary;
      response.headers.set('Content-Range', 'bytes $start-$end/${data.length}');
      response.add(Uint8List.sublistView(data, start, end + 1));
      await response.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    final proxy = await MediaRangeProxy.start('$base/video', '$base/audio');
    final source = PlaybackSource.fromMap({
      'streamUrl': 'https://example.org/video',
      'audioUrl': 'https://example.org/audio',
    }).throughProxy(proxy);
    addTearDown(source.release);
    await source.open(player, current: () => true);
    expect(requested, {'/video', '/audio'});
    expect(player.state.width, 3840);
    expect(player.state.height, 2160);
    expect(
      double.parse(await native.getProperty('container-fps')),
      closeTo(60, 0.1),
    );
    expect(player.state.audioParams.sampleRate, 48000);
    await player.play();
    await player.stream.position
        .firstWhere((time) => time.inMilliseconds >= 250)
        .timeout(const Duration(seconds: 5));
    await player.pause();
    await source.seek(player, const Duration(seconds: 1));
    expect(source.deliveryFailure, isNull);
    expect(await source.stoppedAfterError(player), isFalse);
    final indexed = await PlaybackSource.fromResolved({
      'streamUrl': 'https://example.org/video.m3u8',
      'hlsMaster': '# mpv EDL v0\n${proxy.urls.first}\n!new_stream\n${proxy.urls.last}\n',
      'quality': '2160p',
      'fps': 60,
    }, windowsEdl: true);
    addTearDown(indexed.release);
    await player.stop();
    await indexed.open(player, current: () => true);
    expect(player.state.height, 2160);
    expect(player.state.audioParams.sampleRate, 48000);
    expect(indexed.highFrameRate, isTrue);
    requested.clear();
    native.stallEdl = true;
    await source.open(
      player,
      current: () => true,
      timeout: const Duration(seconds: 4),
    );
    expect(requested, {'/video', '/audio'});
    expect(player.state.height, 2160);
    expect(player.state.audioParams.sampleRate, 48000);
    native.stallEdl = false;
    final deniedProxy = await MediaRangeProxy.start(
      '$base/denied',
      '$base/audio',
    );
    final denied = source.throughProxy(deniedProxy);
    addTearDown(denied.release);
    await expectLater(
      denied.open(
        player,
        current: () => true,
        timeout: const Duration(seconds: 3),
      ),
      throwsA(
        isA<PlaybackFailure>().having(
          (error) => error.message,
          'message',
          contains('HTTP 403'),
        ),
      ),
    );
    expect(denied.denied, isTrue);
    expect(denied.canRefreshDelivery, isFalse);
  }, skip: library == null);
}
