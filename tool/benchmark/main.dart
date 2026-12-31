import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:watchto/soul_night/appearance.dart';

import 'driver.dart';
import 'recorder.dart';
import 'room.dart';

Future<void> main() async {
  if (!kProfileMode || !Platform.isAndroid)
    throw StateError('Android profile only');
  WidgetsFlutterBinding.ensureInitialized();
  final cache = Directory.systemTemp.path;
  if (!cache.contains('/app.watchto.watchto.benchmark/'))
    throw StateError('Wrong package');
  final request = File('$cache/request.json');
  if (!await request.exists()) {
    runApp(const ColoredBox(color: Color(0xff131421)));
    debugPrintSynchronously('WT_READY $cache');
    return;
  }
  final options =
      jsonDecode(await request.readAsString()) as Map<String, dynamic>;
  await request.delete();
  final recorder = Recorder()..start();
  final errors = <String>[];
  FlutterError.onError = (details) {
    if (errors.length < 5) errors.add(details.exceptionAsString());
    FlutterError.presentError(details);
  };
  try {
    final media = options['media'] as String;
    final clip = File('$cache/fixture.mp4');
    if (media != 'none' && !await clip.exists())
      throw StateError('No test clip');
    final room = BenchmarkRoom(
      UiExperience.values.byName(options['theme']),
      LivingTier.values.asNameMap()[options['tier']],
      media,
      clip.uri.toString(),
    );
    recorder.begin('startup', 0);
    runApp(room.app(recorder));
    await Future<void>.delayed(const Duration(seconds: 3));
    recorder.end();
    final position = room.activeRoom!.positionMs;
    if (media == 'playing' && position == 0)
      throw StateError('Clip not advancing');
    if (media == 'paused' && room.bufferedUntilSec == 0)
      throw StateError('Clip not loaded');
    await Driver(
      recorder,
      external: options['external'] == true,
    ).run((options['scenarios'] as List).cast<String>(), options['repeats']);
    if (room.playbackError != null) throw StateError(room.playbackError!);
    recorder.mark('mediaPositionMs', room.activeRoom!.positionMs);
  } catch (error, stack) {
    errors.add('$error\n$stack');
  }
  final output = await recorder.finish();
  output['options'] = options;
  output['errors'] = errors;
  final temp = File('$cache/result.tmp');
  await temp.writeAsString(jsonEncode(output), flush: true);
  await temp.rename('$cache/result.json');
  debugPrintSynchronously('WT_DONE ${errors.length}');
}
