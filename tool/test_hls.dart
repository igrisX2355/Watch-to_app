import 'dart:async';
import 'dart:io';

import 'package:media_kit/media_kit.dart';

Future<void> main(List<String> args) async {
  MediaKit.ensureInitialized();
  final url = File(Platform.environment['HLS_URL_FILE']!).readAsStringSync();
  final player = Player(configuration: const PlayerConfiguration(vo: 'null'));
  final native = player.platform as NativePlayer;
  final errors = <String>[];
  final errorSub = player.stream.error.listen((e) { if (e.isNotEmpty) errors.add(e); });
  try {
    await native.setProperty('ao', 'null');
    await native.setProperty('vid', 'auto');
    await native.setProperty('cache', 'yes');
    await native.setProperty('cache-secs', '25');
    await native.setProperty('demuxer-readahead-secs', '25');
    await native.setProperty('user-agent', 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15');
    await native.setProperty('http-header-fields', 'Referer: https://www.youtube.com/,Origin: https://www.youtube.com');
    await player.open(Media(url), play: false);
    await player.stream.width.firstWhere((w) => (w ?? 0) > 0).timeout(const Duration(seconds: 20));
    await player.play();
    final seconds = args.isEmpty ? 90 : int.parse(args.first);
    await reached(player, seconds, seconds + 40);
    stdout.writeln('Reached ${seconds}s: ${player.state.width}x${player.state.height}, audio=${player.state.audioParams.sampleRate}');
    await player.pause();
    final duration = player.state.duration;
    final target = duration.inSeconds > 200 ? duration.inSeconds ~/ 2 : seconds;
    await player.seek(Duration(seconds: target));
    await player.setRate(1.25);
    await player.play();
    await reached(player, target + 3, 20);
    await player.setRate(1);
    if (errors.isNotEmpty) throw StateError('Player errors: $errors');
    stdout.writeln('PASS HLS: ${seconds}s continuous, seek $target, 1.25x');
    exit(0);
  } catch (error) {
    stderr.writeln('FAIL HLS: $error');
    final s = player.state;
    stderr.writeln('position=${s.position} duration=${s.duration} playing=${s.playing} buffering=${s.buffering} buffered=${s.buffer} completed=${s.completed}');
    exit(1);
  } finally {
    await errorSub.cancel();
    await player.dispose();
  }
}

Future<void> reached(Player player, int seconds, int timeoutSec) async {
  final done = Completer<void>();
  final sub = player.stream.position.listen((p) {
    if (!done.isCompleted && p.inSeconds >= seconds) done.complete();
  });
  final end = player.stream.completed.listen((c) {
    if (!done.isCompleted && c) done.completeError(StateError('Premature end at ${player.state.position}'));
  });
  try {
    await done.future.timeout(Duration(seconds: timeoutSec));
  } finally {
    await sub.cancel();
    await end.cancel();
  }
}
