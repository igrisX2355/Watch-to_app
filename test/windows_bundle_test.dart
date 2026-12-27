import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:watchto/services/media_range_proxy.dart';
import 'package:watchto/services/playback_source.dart';

void main() {
  final library = Platform.environment['WATCHTO_TEST_MPV'];
  test('bundled libmpv opens proxied 2160p video and audio', () async {
    MediaKit.ensureInitialized(libmpv: library);
    final player = Player(configuration: const PlayerConfiguration(vo: 'null'));
    addTearDown(() => PlaybackSource.dispose(player));
    await PlaybackSource.initialize(player);
    final native = player.platform as NativePlayer;
    await native.setProperty('ao', 'null');
    await native.setProperty('vid', 'auto');

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final tracks = {
      '/video': await File('test/fixtures/blank-2160p.webm').readAsBytes(),
      '/audio': await File('test/fixtures/silence.m4a').readAsBytes(),
    };
    final requested = <String>{};
    server.listen((request) async {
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
    expect(player.state.audioParams.sampleRate, 48000);
    await player.play();
    await player.stream.position
        .firstWhere((time) => time.inMilliseconds >= 250)
        .timeout(const Duration(seconds: 5));
    await player.pause();
    await source.seek(player, const Duration(seconds: 1));
    expect(source.deliveryFailure, isNull);
  }, skip: library == null);
}
