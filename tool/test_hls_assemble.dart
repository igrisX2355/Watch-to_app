import 'dart:async';
import 'dart:io';

import 'package:media_kit/media_kit.dart';

Future<void> main(List<String> args) async {
  final master = File(args[0]).readAsStringSync();
  final maxHeight = int.parse(args[1]);
  final seconds = args.length > 2 ? int.parse(args[2]) : 95;
  final assembled = assemble(master, maxHeight);
  stdout.writeln('Picked ${assembled.width}x${assembled.height} audio=${assembled.audioGroup} codecs=${assembled.codecs}');
  final playlist = File('${Directory.systemTemp.path}/watchto_hls_${maxHeight}_${DateTime.now().microsecondsSinceEpoch}.m3u8');
  playlist.writeAsStringSync(assembled.text);
  MediaKit.ensureInitialized();
  final player = Player(configuration: const PlayerConfiguration(vo: 'null'));
  final native = player.platform as NativePlayer;
  final errors = <String>[];
  var bufferStalls = 0;
  var wasBuffering = false;
  var maxBuffered = Duration.zero;
  final subs = [
    player.stream.error.listen((e) { if (e.isNotEmpty) errors.add(e); }),
    player.stream.buffering.listen((b) {
      if (b && !wasBuffering) bufferStalls++;
      wasBuffering = b;
    }),
    player.stream.buffer.listen((b) { if (b > maxBuffered) maxBuffered = b; }),
  ];
  try {
    await native.setProperty('ao', 'null');
    await native.setProperty('vid', 'auto');
    await native.setProperty('cache', 'yes');
    await native.setProperty('cache-secs', '25');
    await native.setProperty('demuxer-readahead-secs', '25');
    await native.setProperty('demuxer-lavf-o', 'protocol_whitelist=file,http,https,tcp,tls,crypto,data');
    await native.setProperty('user-agent', 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15');
    await native.setProperty('http-header-fields', 'Referer: https://www.youtube.com/,Origin: https://www.youtube.com');
    await player.open(Media(playlist.path), play: false);
    await player.stream.width.firstWhere((w) => (w ?? 0) > 0).timeout(const Duration(seconds: 60));
    // A master with a separate audio rendition: mpv defaults to audio-only unless both are selected.
    await native.command(['set', 'vid', '1']);
    await native.command(['set', 'aid', '1']);
    await player.play();
    await player.stream.audioParams.firstWhere((p) => p.sampleRate != null).timeout(const Duration(seconds: 30));
    await reached(player, seconds, seconds + 45);
    final height = player.state.height ?? 0;
    if (height > maxHeight && maxHeight > 0) throw StateError('Quality $height > $maxHeight');
    stdout.writeln('Reached ${seconds}s: ${player.state.width}x$height audio=${player.state.audioParams.sampleRate}');
    final pos = player.state.position;
    stdout.writeln('BUFFER at ${pos.inSeconds}s: ahead=${(maxBuffered - pos).inSeconds}s max=${maxBuffered.inSeconds}s stalls=$bufferStalls');
    await player.pause();
    final duration = player.state.duration;
    final target = duration.inSeconds > 200 ? duration.inSeconds ~/ 2 : seconds;
    await player.seek(Duration(seconds: target));
    await player.setRate(1.25);
    await player.play();
    await reached(player, target + 3, 25);
    if (double.tryParse(await native.getProperty('speed')) != 1.25) throw StateError('Speed failed');
    await player.setRate(1);
    if (errors.isNotEmpty) throw StateError('Errors: $errors');
    stdout.writeln('PASS ${assembled.width}x${assembled.height}: ${seconds}s continuous, seek $target, 1.25x, audio ok');
    exit(0);
  } catch (error) {
    stderr.writeln('FAIL: $error');
    final s = player.state;
    stderr.writeln('position=${s.position} duration=${s.duration} playing=${s.playing} buffering=${s.buffering} completed=${s.completed}');
    exit(1);
  } finally {
    for (final sub in subs) { await sub.cancel(); }
    await player.dispose();
    try { playlist.deleteSync(); } catch (_) {}
  }
}

class Assembled {
  Assembled(this.text, this.width, this.height, this.audioGroup, this.codecs);
  final String text;
  final int width;
  final int height;
  final String audioGroup;
  final String codecs;
}

Assembled assemble(String master, int maxHeight) {
  final lines = master.split(RegExp(r'\r?\n'));
  String? audioUri;
  String? audioLine;
  String? audioGroup;
  String? variantLine;
  String? variantUri;
  var width = 0;
  var height = 0;
  String? chosenGroup;
  var chosenCodecs = '';
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (!line.startsWith('#EXT-X-STREAM-INF')) continue;
    final resolution = RegExp(r'RESOLUTION=(\d+)x(\d+)').firstMatch(line);
    if (resolution == null) continue;
    final w = int.parse(resolution.group(1)!);
    final h = int.parse(resolution.group(2)!);
    if (maxHeight > 0 && h > maxHeight) continue;
    if (h < height || (h == height && w <= width)) continue;
    final uri = lines.skip(i + 1).firstWhere((l) => l.isNotEmpty && !l.startsWith('#'), orElse: () => '');
    if (uri.isEmpty) continue;
    width = w;
    height = h;
    variantLine = line;
    variantUri = uri;
    chosenGroup = RegExp(r'AUDIO="([^"]+)"').firstMatch(line)?.group(1);
    chosenCodecs = RegExp(r'CODECS="([^"]+)"').firstMatch(line)?.group(1) ?? '';
  }
  if (variantUri == null) throw StateError('No variant <= ${maxHeight}p');
  if (chosenGroup != null) {
    for (final line in lines) {
      if (!line.startsWith('#EXT-X-MEDIA')) continue;
      if (!line.contains('TYPE=AUDIO')) continue;
      final group = RegExp(r'GROUP-ID="([^"]+)"').firstMatch(line)?.group(1);
      if (group != chosenGroup) continue;
      audioLine = line;
      audioGroup = group;
      audioUri = RegExp(r'URI="([^"]+)"').firstMatch(line)?.group(1);
      break;
    }
  }
  final out = StringBuffer()
    ..writeln('#EXTM3U')
    ..writeln('#EXT-X-VERSION:6');
  if (audioLine != null) out.writeln(audioLine);
  out
    ..writeln(variantLine)
    ..writeln(variantUri);
  return Assembled(out.toString(), width, height, audioGroup ?? (audioUri == null ? 'none' : 'inline'), chosenCodecs);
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
