import 'dart:async';
import 'dart:io';
import 'package:media_kit/media_kit.dart';

Future<void> main(List<String> args) async {
  MediaKit.ensureInitialized();
  final player = Player(configuration: const PlayerConfiguration(vo: 'null'));
  final native = player.platform as NativePlayer;
  final errors = <String>[];
  final sub = player.stream.error.listen((e) { if (e.isNotEmpty) errors.add(e); });
  try {
    await native.setProperty('ao', 'null');
    await native.setProperty('vid', 'auto');
    await native.setProperty('cache', 'yes');
    await native.setProperty('cache-secs', '25');
    await native.setProperty('demuxer-readahead-secs', '25');
    await native.setProperty('user-agent', 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15');
    await native.setProperty('http-header-fields', 'Referer: https://www.youtube.com/,Origin: https://www.youtube.com');
    await player.open(Media(args[0]), play: false);
    await player.stream.width.firstWhere((w) => (w ?? 0) > 0).timeout(const Duration(seconds: 40));
    final audio = await player.stream.audioParams.firstWhere((p) => p.sampleRate != null, orElse: () => const AudioParams()).timeout(const Duration(seconds: 12)).then((p) => p.sampleRate).catchError((_) => null);
    await player.play();
    await player.stream.position.firstWhere((p) => p.inSeconds >= 5).timeout(const Duration(seconds: 20));
    stdout.writeln('OK ${player.state.width}x${player.state.height} audio=$audio pos=${player.state.position} errors=$errors');
    exit(0);
  } catch (e) {
    stderr.writeln('FAIL $e state=${player.state.width}x${player.state.height} audio=${player.state.audioParams.sampleRate} pos=${player.state.position}');
    exit(1);
  } finally { await sub.cancel(); await player.dispose(); }
}
