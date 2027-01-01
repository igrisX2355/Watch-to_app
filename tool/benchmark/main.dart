import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:watchto/soul_night/appearance.dart';

import 'driver.dart';
import 'recorder.dart';
import 'room.dart';

class BenchmarkStatus extends StatelessWidget {
  const BenchmarkStatus({super.key, this.failed = false});

  final bool failed;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(),
    home: Scaffold(
      backgroundColor: const Color(0xff131421),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    failed ? Icons.error_outline : Icons.speed_rounded,
                    size: 48,
                    color: const Color(0xffc4b5fd),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    failed ? 'Benchmark stopped' : 'Benchmark ready',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    failed
                        ? 'The test could not finish. Check the on-device runner output.'
                        : 'No test is running. The on-device test runner starts this app automatically.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'For videos and rooms, open Soul Watch instead.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> main() async {
  if (!kProfileMode || !Platform.isAndroid)
    throw StateError('Android profile only');
  WidgetsFlutterBinding.ensureInitialized();
  final cache = Directory.systemTemp.path;
  if (!cache.contains('/app.watchto.watchto.benchmark/'))
    throw StateError('Wrong package');
  try {
    await runBenchmark(Directory(cache));
  } catch (error, stack) {
    runApp(const BenchmarkStatus(failed: true));
    debugPrintSynchronously('WT_FAILED');
    FlutterError.reportError(
      FlutterErrorDetails(exception: error, stack: stack),
    );
  }
}

Future<void> runBenchmark(Directory directory) async {
  final cache = directory.path;
  final request = File('$cache/request.json');
  if (!await request.exists()) {
    runApp(const BenchmarkStatus());
    debugPrintSynchronously('WT_READY $cache');
    return;
  }
  final options =
      jsonDecode(await request.readAsString()) as Map<String, dynamic>;
  await request.delete();
  final recorder = Recorder()..start();
  final previousHandler = FlutterError.onError;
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
  final output = await recorder.finish().whenComplete(() {
    FlutterError.onError = previousHandler;
  });
  output['options'] = options;
  output['errors'] = errors;
  final temp = File('$cache/result.tmp');
  await temp.writeAsString(jsonEncode(output), flush: true);
  await temp.rename('$cache/result.json');
  if (errors.isNotEmpty) runApp(const BenchmarkStatus(failed: true));
  debugPrintSynchronously('WT_DONE ${errors.length}');
}
