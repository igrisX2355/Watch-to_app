import 'dart:io';
import 'package:media_kit/media_kit.dart';
Future<void> main(List<String> args) async {
  MediaKit.ensureInitialized();
  final player = Player(configuration: const PlayerConfiguration(vo: 'null'));
  final native = player.platform as NativePlayer;
  try {
    await native.setProperty('ao', 'null');
    await native.setProperty('user-agent', 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15');
    await native.setProperty('http-header-fields', 'Referer: https://www.youtube.com/,Origin: https://www.youtube.com');
    await player.open(Media(args[0]), play: false);
    await Future<void>.delayed(const Duration(seconds: 6));
    await native.command(['set', 'vid', '1']);
    await native.command(['set', 'aid', '1']);
    await native.command(['set', 'pause', 'no']);
    await Future<void>.delayed(const Duration(seconds: 8));
    stdout.writeln('track-list = ${await native.getProperty('track-list')}');
    stdout.writeln('state ${player.state.width}x${player.state.height} audio=${player.state.audioParams.sampleRate} pos=${player.state.position} playing=${player.state.playing}');
    exit(0);
  } catch (e) { stderr.writeln('ERR $e'); exit(1); }
  finally { await player.dispose(); }
}
