import 'dart:async';
import 'dart:io';
import 'package:media_kit/media_kit.dart';
Future<void> main() async {
  MediaKit.ensureInitialized();
  final url = File(Platform.environment['HLS_URL_FILE']!).readAsStringSync();
  final player = Player(configuration: const PlayerConfiguration(vo: 'null', logLevel: MPVLogLevel.v));
  final native = player.platform as NativePlayer;
  final sub = player.stream.log.listen((e) {
    if (e.text.contains('://') || e.text.contains('videoplayback') || e.text.length > 300) return;
    stderr.writeln('${e.prefix}: ${e.text}');
  });
  final err = player.stream.error.listen((e) => stderr.writeln('ERROR: $e'));
  try {
    await native.setProperty('ao', 'null');
    await native.setProperty('user-agent', 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15');
    await native.setProperty('http-header-fields', 'Referer: https://www.youtube.com/,Origin: https://www.youtube.com');
    await player.open(Media(url), play: true);
    await Future<void>.delayed(const Duration(seconds: 15));
    stderr.writeln('STATE ${player.state.width}x${player.state.height} pos=${player.state.position} buffering=${player.state.buffering}');
  } finally { await sub.cancel(); await err.cancel(); await player.dispose(); exit(0); }
}
