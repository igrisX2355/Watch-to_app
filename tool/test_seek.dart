import 'dart:io';

import 'package:media_kit/media_kit.dart';
import 'package:watchto/services/hls_server_io.dart';
import 'package:watchto/services/playback_source.dart';
import 'test_stream.dart' show advance, probeSeeks;

Future<String> indexedFixture(Directory directory, String root) async {
  final video = Uri.https('fixture.invalid', '/video.m3u8');
  final index = LocalHlsServer.fragmentIndex(
    await File('${directory.path}/video.m3u8').readAsString(),
    video,
    video.resolve('audio.m3u8'),
    audioText: await File('${directory.path}/audio.m3u8').readAsString(),
  );
  return index.replaceAllMapped(
    RegExp(r'%\d+%https://fixture\.invalid/([\w.-]+)'),
    (match) {
      final local = '$root/${match[1]}';
      return '%${local.length}%$local';
    },
  );
}

Future<void> main(List<String> args) async {
  MediaKit.ensureInitialized();
  final directory = Directory(args.first);
  final expectedHeight = args.length > 1 ? int.parse(args[1]) : null;
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final name = request.uri.pathSegments.last;
    final file = File('${directory.path}/$name');
    if (!RegExp(r'^[\w-]+\.(ts|m3u8|mp4|m4s)$').hasMatch(name) || !await file.exists()) {
      request.response.statusCode = 404;
      await request.response.close();
      return;
    }
    request.response.contentLength = await file.length();
    await file.openRead().pipe(request.response);
  });
  final player = Player(configuration: const PlayerConfiguration(vo: 'null'));
  final native = player.platform as NativePlayer;
  try {
    await native.setProperty('ao', 'null');
    await PlaybackSource.initialize(player);
    final master = File('${directory.path}/master.m3u8');
    final root = 'http://127.0.0.1:${server.port}';
    final playlist = expectedHeight != null
        ? await indexedFixture(directory, root)
        : await master.exists()
        ? (await master.readAsString()).replaceAllMapped(
            RegExp(r'test\d+\.m3u8'),
            (match) => '$root/${match[0]}',
          )
        : '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000000\n$root/test.m3u8\n';
    final source = PlaybackSource.fromMap({'hlsMaster': playlist});
    if (expectedHeight != null) {
      await source.open(player, current: () => true);
      await player.play();
      await advance(player, 1000);
      if (player.state.height != expectedHeight) {
        throw StateError('Expected ${expectedHeight}p, got ${player.state.height}p');
      }
      stdout.writeln('Output ${player.state.width}x${player.state.height}');
      await probeSeeks(player, source);
      stdout.writeln('PASS ${expectedHeight}p: four indexed A/V seeks');
      source.release();
      return;
    }
    const start = Duration(seconds: 78);
    await source.open(player, current: () => true, start: start);
    await player.play();
    await player.stream.position
        .firstWhere((time) => (time - start).abs().inSeconds <= 2)
        .timeout(const Duration(seconds: 5));
    stdout.writeln('PASS opened at ${player.state.position}');
    for (final seconds in [79, 157, 23, 33, 111]) {
      if (seconds == 111) {
        await source.seek(player, const Duration(seconds: 128));
        await source.seek(player, const Duration(seconds: 62));
      }
      final target = Duration(seconds: seconds);
      final keyframe = source.keyframeJump(
        player.state.position,
        target,
        player.state.buffer,
      );
      await source.seek(player, target);
      await player.stream.position
          .firstWhere((time) => (time - target).abs().inSeconds <= 4)
          .timeout(const Duration(seconds: 12));
      await Future<void>.delayed(const Duration(milliseconds: 700));
      final before = await player.screenshot(format: null);
      final audio = double.parse(await native.getProperty('audio-pts'));
      await Future<void>.delayed(const Duration(milliseconds: 800));
      final after = await player.screenshot(format: null);
      final advanced =
          double.parse(await native.getProperty('audio-pts')) - audio;
      final drift = double.parse(await native.getProperty('avsync'));
      if (before == null ||
          after == null ||
          before.isEmpty ||
          after.isEmpty ||
          !Iterable<int>.generate(before.length)
              .any((index) => before[index] != after[index]) ||
          !advanced.isFinite ||
          advanced < .4 ||
          !drift.isFinite ||
          drift.abs() > .25) {
        throw StateError('Stalled at $seconds: audio=$advanced drift=$drift');
      }
      stdout.writeln(
        'PASS target=$seconds keyframe=$keyframe moving frames, audio advanced=${advanced.toStringAsFixed(2)}s drift=${drift}s',
      );
    }
    source.release();
  } catch (error, stack) {
    stderr.writeln('$error\n$stack');
    exitCode = 1;
  } finally {
    await PlaybackSource.dispose(player);
    await server.close(force: true);
    exit(exitCode);
  }
}
