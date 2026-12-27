import 'dart:async';
import 'dart:io';

import 'package:media_kit/media_kit.dart';
import 'package:watchto/services/playback_source.dart';

Future<void> main() async {
  MediaKit.ensureInitialized();
  final player = Player(configuration: const PlayerConfiguration(vo: 'null'));
  final native = player.platform as NativePlayer;
  final directory = await Directory.systemTemp.createTemp('watchto-buffer-');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final resume = Completer<void>();
  try {
    await native.setProperty('ao', 'null');
    await native.setProperty('vid', 'auto');
    await PlaybackSource.initialize(player);
    for (final entry in {
      'cache': 'yes',
      'cache-pause': 'yes',
      'cache-pause-initial': 'yes',
      'cache-pause-wait': '0.5',
      'cache-secs': '25',
      'demuxer-readahead-secs': '25',
      'demuxer-max-bytes': '${64 * 1024 * 1024}',
    }.entries) {
      final actual = await native.getProperty(entry.key);
      if (actual != entry.value &&
          (double.tryParse(actual) == null ||
              double.tryParse(actual) != double.tryParse(entry.value))) {
        throw StateError('${entry.key}: expected ${entry.value}, got $actual');
      }
    }
    final file = File('${directory.path}/pattern.mp4');
    final encode = await Process.run('ffmpeg', [
      '-v',
      'error',
      '-f',
      'lavfi',
      '-i',
      'testsrc2=s=320x180:r=24',
      '-f',
      'lavfi',
      '-i',
      'anullsrc=r=48000:cl=stereo',
      '-t',
      '96',
      '-c:v',
      'libx264',
      '-preset',
      'ultrafast',
      '-g',
      '24',
      '-c:a',
      'aac',
      '-movflags',
      '+faststart',
      file.path,
    ]);
    if (encode.exitCode != 0) throw StateError('${encode.stderr}');
    final size = await file.length();
    final boundary = size ~/ 12;
    server.listen((request) async {
      final response = request.response;
      final range = request.headers.value('range');
      final start = range == null
          ? 0
          : int.parse(range.split('=')[1].split('-')[0]);
      response.headers.set('accept-ranges', 'bytes');
      response.headers.set('content-type', 'video/mp4');
      if (range != null) {
        response.statusCode = HttpStatus.partialContent;
        response.headers.set('content-range', 'bytes $start-${size - 1}/$size');
      }
      response.contentLength = size - start;
      try {
        if (start < boundary && !resume.isCompleted) {
          await response.addStream(file.openRead(start, boundary));
          await response.flush();
          await resume.future;
          await response.addStream(file.openRead(boundary));
        } else {
          await response.addStream(file.openRead(start));
        }
        await response.close();
      } on SocketException {
        return;
      }
    });
    await player.open(Media('http://127.0.0.1:${server.port}/pattern.mp4'));
    await reached(player, 2);
    final deadline = DateTime.now().add(const Duration(seconds: 12));
    while (await native.getProperty('paused-for-cache') != 'yes') {
      if (DateTime.now().isAfter(deadline)) throw StateError('No cache pause');
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!player.state.playing || !player.state.buffering) {
      throw StateError('Buffering changed play intent');
    }
    final stalled = player.state.position;
    stdout.writeln('Cache pause at $stalled');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if ((player.state.position - stalled).abs().inMilliseconds > 150) {
      throw StateError('Playback moved during starvation');
    }
    resume.complete();
    await reached(player, stalled.inSeconds + 2);
    if (player.state.buffering || !player.state.playing)
      throw StateError('Did not recover');
    await player.pause();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final ahead = player.state.buffer - player.state.position;
    if (player.state.playing || ahead.inSeconds < 15)
      throw StateError('Read-ahead: $ahead');
    await player.seek(const Duration(seconds: 72));
    await player.play();
    await reached(player, 73);
    await player.seek(const Duration(seconds: 12));
    await player.stream.position
        .firstWhere((time) => time.inSeconds == 13)
        .timeout(const Duration(seconds: 6));
    if (player.state.width != 320 ||
        player.state.audioParams.sampleRate != 48000) {
      throw StateError('Missing audio or video');
    }
    stdout.writeln(
      'PASS: automatic rebuffer, ${ahead.inSeconds}s ahead, pause, forward/back seek, A/V decode',
    );
  } finally {
    if (!resume.isCompleted) resume.complete();
    await PlaybackSource.dispose(player);
    await server.close(force: true);
    await directory.delete(recursive: true);
  }
  exit(0);
}

Future<void> reached(Player player, int seconds) => player.stream.position
    .firstWhere((time) => time.inSeconds >= seconds)
    .timeout(const Duration(seconds: 12));
