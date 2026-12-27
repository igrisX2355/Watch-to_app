import 'dart:async';
import 'dart:io';

import 'package:media_kit/media_kit.dart';
import 'package:watchto/services/native_core.dart';
import 'package:watchto/services/playback_source.dart';

Future<void> main(List<String> ids) async {
  MediaKit.ensureInitialized();
  final trace = Platform.environment.containsKey('WATCHTO_TRACE');
  final player = Player(
    configuration: PlayerConfiguration(
      title: 'Watchto',
      vo: 'null',
      logLevel: trace ? MPVLogLevel.v : MPVLogLevel.error,
    ),
  );
  final native = player.platform as NativePlayer;
  final errors = <String>[];
  final subscription = player.stream.error.listen((message) {
    if (message.isNotEmpty) errors.add(redact(message));
  });
  final log = trace
      ? player.stream.log.listen((event) {
          if (event.text.contains('://') ||
              event.text.contains('videoplayback') ||
              event.text.length > 240)
            return;
          stderr.writeln('${event.prefix}: ${event.text}');
        })
      : null;
  try {
    await native.setProperty('ao', 'null');
    await native.setProperty('vid', 'auto');
    await PlaybackSource.initialize(player);
    stdout.writeln(
      'Read-ahead: ${await native.getProperty('cache-secs')}s; startup/rebuffer: ${await native.getProperty('cache-pause-wait')}s',
    );
    if (ids.isEmpty) {
      ids = ['jNQXAC9IVRw', 'xgSpG8UmStk:360:65', '3AYEIes83I8:720'];
    }
    for (final spec in ids) {
      errors.clear();
      try {
        final parts = spec.split(':');
        final videoOnly = parts.last == 'video';
        final height = parts.length > 1 ? int.parse(parts[1]) : null;
        final elapsed = Stopwatch()..start();
        final data = await NativeCore.stream(
          parts.first,
          maxHeight: height,
        ).timeout(const Duration(seconds: 20));
        stdout.writeln('Resolved in ${elapsed.elapsedMilliseconds} ms');
        if (Platform.environment.containsKey('WATCHTO_MANIFEST')) {
          final client = HttpClient();
          try {
            for (final key in ['hlsUrl', 'hlsAudioUrl']) {
              final request = await client.getUrl(
                Uri.parse(data[key] as String),
              );
              final response = await request.close();
              final text = await response
                  .transform(systemEncoding.decoder)
                  .join();
              stdout.writeln('$key ${response.statusCode} ${text.length}');
              stdout.writeln(redact(text).split('\n').take(13).join('\n'));
            }
          } finally {
            client.close(force: true);
          }
          continue;
        }
        if (videoOnly && data['audioUrl'] == null)
          throw StateError('No video-only stream');
        final source = await PlaybackSource.fromResolved({
          ...data,
          if (videoOnly) 'audioUrl': null,
        });
        stdout.writeln(
          '$spec: ${data['quality']} ${data['mime']} source=${data['source']} HLS audio=${source.audioUrl != null}',
        );
        final start = int.tryParse(Platform.environment['WATCHTO_START'] ?? '');
        await source.open(
          player,
          current: () => true,
          start: start == null ? null : Duration(seconds: start),
        );
        stdout.writeln('Tracks ready at ${elapsed.elapsedMilliseconds} ms');
        if (player.state.playing ||
            await native.getProperty('pause') != 'yes') {
          throw StateError('Started before the room requested play');
        }
        if (trace) stdout.writeln('Playing from start');
        await player.play();
        await advance(player, 100);
        stdout.writeln('Playing at ${elapsed.elapsedMilliseconds} ms');
        await advance(player, ((start ?? 0) + 1) * 1000);
        if (Platform.environment.containsKey('WATCHTO_SEEK_PROBE')) {
          try {
            stdout.writeln(
              'Output: ${player.state.width}x${player.state.height} duration=${player.state.duration}',
            );
            if (data['resolution'] !=
                    '${player.state.width}x${player.state.height}' ||
                (player.state.audioParams.sampleRate ?? 0) == 0) {
              throw StateError('Decoded tracks do not match resolved stream');
            }
            await probeSeeks(player, source);
            if (errors.isNotEmpty) throw StateError('Player error');
            stdout.writeln('PASS $spec: four A/V seeks');
            await player.stop();
          } finally {
            source.release();
          }
          continue;
        }
        if (parts.length > 2 && parts[2] != 'video') {
          final seconds = int.parse(parts[2]);
          await advance(
            player,
            seconds * 1000,
            timeout: Duration(seconds: seconds + 10),
          );
          stdout.writeln('Reached ${seconds}s of continuous playback');
        }
        final width = player.state.width ?? 0;
        final decodedHeight = player.state.height ?? 0;
        final sampleRate = player.state.audioParams.sampleRate ?? 0;
        if (width == 0 || decodedHeight == 0 || (!videoOnly && sampleRate == 0))
          throw StateError('Missing A/V output');
        if (height != null && decodedHeight > height && width > height)
          throw StateError('Quality mismatch');
        await player.pause();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        final paused = player.state.position;
        await Future<void>.delayed(const Duration(milliseconds: 400));
        if (player.state.playing ||
            (player.state.position - paused).abs().inMilliseconds > 100) {
          throw StateError('Pause failed');
        }
        final duration = player.state.duration.inSeconds;
        final target = duration > 90 ? duration ~/ 2 : 5;
        if (trace) stdout.writeln('Seeking to $target / $duration');
        await source.seek(player, Duration(seconds: target));
        await player.setRate(1.25);
        await player.play();
        await advance(player, (target + 1) * 1000);
        if (double.tryParse(await native.getProperty('speed')) != 1.25) {
          throw StateError('Playback speed mismatch');
        }
        await player.setRate(1);
        final offset = double.tryParse(await native.getProperty('avsync'));
        if (!videoOnly &&
            (offset == null || !offset.isFinite || offset.abs() > 0.25))
          throw StateError('A/V offset: $offset');
        if (errors.isNotEmpty) throw StateError('Player error');
        final deliveryError = PlaybackSource.takeError(player);
        if (deliveryError != null) throw StateError(deliveryError);
        stdout.writeln(
          'PASS $spec: $width x $decodedHeight, $sampleRate Hz, pause/seek ${target}s/resume at 1.25x, A/V offset ${offset}s',
        );
      } catch (error) {
        exitCode = 1;
        stderr.writeln('FAIL $spec: ${redact(error.toString())} $errors');
        final deliveryError = PlaybackSource.takeError(player);
        if (deliveryError != null) stderr.writeln(deliveryError);
        final state = player.state;
        stderr.writeln(
          'position=${state.position}, duration=${state.duration}, playing=${state.playing}, buffering=${state.buffering}, buffered=${state.buffer}, completed=${state.completed}',
        );
        await player.stop();
      }
    }
  } finally {
    await log?.cancel();
    await subscription.cancel();
    await PlaybackSource.dispose(player);
  }
  exit(exitCode);
}

String redact(String text) =>
    text.replaceAll(RegExp(r'(?:https?|watchto)://\S+'), '[URL]');

Future<void> probeSeeks(Player player, PlaybackSource source) async {
  final native = player.platform as NativePlayer;
  Future<double?> sample() async {
    final audio = double.tryParse(await native.getProperty('audio-pts'));
    final drift = await native.getProperty('avsync');
    final state = player.state;
    stdout.writeln(
      'position=${state.position} audio=$audio avsync=$drift buffering=${state.buffering} buffered=${state.buffer} playing=${state.playing}',
    );
    return audio;
  }

  for (final seconds in [player.state.position.inSeconds + 78, 157, 23, 101]) {
    final target = Duration(seconds: seconds);
    final state = player.state;
    final keyframe = source.keyframeJump(state.position, target, state.buffer);
    stdout.writeln('from=${state.position} target=$target keyframe=$keyframe');
    await source.seek(player, target);
    await player.stream.position
        .firstWhere((time) => (time - target).abs().inSeconds <= 6)
        .timeout(const Duration(seconds: 15));
    final deadline = Stopwatch()..start();
    double? audio;
    do {
      await Future<void>.delayed(const Duration(seconds: 1));
      audio = await sample();
    } while (audio == null && deadline.elapsed.inSeconds < 15);
    if (audio == null) throw StateError('No audio timestamp after seek');
    final before = await player.screenshot(format: null);
    final dropsBefore = await native.getProperty('frame-drop-count');
    await Future<void>.delayed(const Duration(seconds: 3));
    final beforeCapture = await native.getProperty('avsync');
    final after = await player.screenshot(format: null);
    final dropsAfter = await native.getProperty('frame-drop-count');
    final end = await sample();
    if (end == null) throw StateError('Audio timestamp lost after seek');
    final delta = end - audio;
    final drift = await native.getProperty('avsync');
    if (before == null ||
        after == null ||
        before.isEmpty ||
        before.length != after.length) {
      throw StateError('No comparable frames');
    }
    final changed = Iterable<int>.generate(before.length)
        .any((index) => before[index] != after[index]);
    stdout.writeln(
      'position=${player.state.position} audioDelta=$delta frameChanged=$changed voDrops=$dropsBefore->$dropsAfter avsyncBeforeCapture=$beforeCapture avsync=$drift buffering=${player.state.buffering}',
    );
    final offset = double.tryParse(drift);
    if (!changed ||
        !delta.isFinite ||
        delta < 1 ||
        player.state.buffering ||
        (audio - seconds).abs() > 8) {
      throw StateError('Check stalled sample');
    }
    if (offset == null || !offset.isFinite || offset.abs() > 0.25) {
      throw StateError('A/V offset: $offset');
    }
  }
}

Future<void> advance(
  Player player,
  int targetMs, {
  Duration timeout = const Duration(seconds: 12),
}) async {
  final done = Completer<void>();
  final position = player.stream.position.listen((time) {
    if (!done.isCompleted && time.inMilliseconds >= targetMs) done.complete();
  });
  final end = player.stream.completed.listen((completed) {
    if (!done.isCompleted && completed)
      done.completeError(StateError('Premature end'));
  });
  try {
    await done.future.timeout(timeout);
  } finally {
    await position.cancel();
    await end.cancel();
  }
}
