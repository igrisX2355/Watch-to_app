import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'diagnostic_capture.dart';
import 'windows_media_worker.dart';

class WindowsDiagnostics extends ChangeNotifier {
  static final instance = WindowsDiagnostics();
  static const _channel = MethodChannel('watchto/player');
  bool get available => Platform.isWindows;
  bool running = false, exporting = false;
  String? exportedPath, failure;
  DiagnosticCapture? _capture;
  Timer? _sampleTimer, _deadline;
  bool _sampling = false;
  int _generation = 0;
  Map<String, Object?> _metadata = {};

  static void record(String name, Map<String, Object?> values) {
    final self = instance;
    if (self.running)
      self._capture?.event(name, developer.Timeline.now, values);
  }

  void start() {
    if (!available || running || exporting) return;
    _generation++;
    _capture = DiagnosticCapture();
    exportedPath = failure = null;
    _metadata = {
      'schema': 1,
      'startedUtc': DateTime.now().toUtc().toIso8601String(),
      'buildCommit': const String.fromEnvironment(
        'WATCHTO_BUILD_SHA',
        defaultValue: 'local',
      ),
      'buildMode': kReleaseMode
          ? 'release'
          : kProfileMode
          ? 'profile'
          : 'debug',
      'os': Platform.operatingSystemVersion,
      'processors': Platform.numberOfProcessors,
      'gpuUtilization': 'unavailable; use optional Windows ETW helper',
      'physicalPresentation': 'not measured by Flutter FrameTiming',
    };
    running = true;
    SchedulerBinding.instance.addTimingsCallback(_frames);
    _sampleTimer = Timer.periodic(const Duration(seconds: 1), (_) => _sample());
    _deadline = Timer(const Duration(minutes: 5), _stop);
    _hardware(_generation);
    _sample();
    notifyListeners();
  }

  Future<void> _hardware(int generation) async {
    try {
      final hardware = await Isolate.run(_readHardware);
      if (generation == _generation) _metadata['hardware'] = hardware;
    } catch (_) {
      if (generation == _generation) _metadata['hardware'] = 'unavailable';
    }
  }

  void _frames(List<ui.FrameTiming> frames) {
    if (!running) return;
    final view = ui.PlatformDispatcher.instance.implicitView;
    final hz = (view?.display.refreshRate ?? 60).clamp(1, 360).toDouble();
    _metadata['display'] = {
      'refreshHz': hz,
      'scale': view?.devicePixelRatio,
      'width': view?.physicalSize.width,
      'height': view?.physicalSize.height,
    };
    for (final frame in frames) {
      _capture!.frame(
        start: frame.timestampInMicroseconds(ui.FramePhase.buildStart),
        rasterStart: frame.timestampInMicroseconds(ui.FramePhase.rasterStart),
        uiUs: frame.buildDuration.inMicroseconds,
        rasterUs: frame.rasterDuration.inMicroseconds,
        spanUs: frame.totalSpan.inMicroseconds,
        vsyncUs: frame.vsyncOverhead.inMicroseconds,
        refreshHz: hz,
      );
    }
  }

  Future<void> _sample() async {
    if (!running || _sampling) return;
    _sampling = true;
    final generation = _generation;
    try {
      final data = await Isolate.run(() => windowsMediaCommand('status'));
      if (generation != _generation || !running) return;
      record('voice', data.cast<String, Object?>());
      if (data['input'] case final Map input)
        record('voice.input', input.cast<String, Object?>());
      if (data['output'] case final Map output)
        record('voice.output', output.cast<String, Object?>());
      if (data['probe'] case final Map probe)
        record('voice.probe', probe.cast<String, Object?>());
      final native = await _channel.invokeMapMethod<String, dynamic>(
        'diagnosticSample',
      );
      if (generation != _generation || !running) return;
      record('process', {'rssBytes': ProcessInfo.currentRss, ...?native});
    } catch (_) {
      if (generation == _generation)
        record('diagnostic.sample', {'category': 'UNAVAILABLE'});
    } finally {
      _sampling = false;
    }
  }

  void _stop() {
    if (!running) return;
    record('capture.stop', {});
    running = false;
    _sampleTimer?.cancel();
    _deadline?.cancel();
    SchedulerBinding.instance.removeTimingsCallback(_frames);
    notifyListeners();
  }

  Future<void> stopAndExport() async {
    if (exporting || _capture == null) return;
    _stop();
    exporting = true;
    failure = null;
    notifyListeners();
    final data = _capture!.snapshot();
    final metadata = Map<String, Object?>.of(_metadata);
    try {
      exportedPath = await Isolate.run(() => _export(data, metadata));
    } catch (_) {
      failure = 'Export failed. Check free space and try again.';
    } finally {
      exporting = false;
      notifyListeners();
    }
  }
}

Future<Object> _readHardware() async {
  final system = Platform.environment['SystemRoot'] ?? r'C:\Windows';
  final reply = await Process.run(
    '$system/System32/WindowsPowerShell/v1.0/powershell.exe',
    [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      r'@{cpu=@(Get-CimInstance Win32_Processor | Select-Object -ExpandProperty Name);gpu=@(Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion)} | ConvertTo-Json -Depth 3',
    ],
  ).timeout(const Duration(seconds: 20));
  if (reply.exitCode != 0) return 'unavailable';
  return jsonDecode((reply.stdout as String).trim()) as Object;
}

Future<String> _export(
  Map<String, Object> data,
  Map<String, Object?> metadata,
) async {
  final frames = (data['frames'] as List).cast<Map<String, num>>();
  final events = (data['events'] as List).cast<Map<String, Object>>();
  final trace = <Map<String, Object?>>[
    for (final (id, name) in [
      (1, 'Flutter UI'),
      (2, 'Flutter raster'),
      (3, 'App events'),
    ])
      {
        'name': 'thread_name',
        'ph': 'M',
        'pid': 1,
        'tid': id,
        'args': {'name': name},
      },
    for (final frame in frames) ...[
      {
        'name': 'Frame',
        'cat': 'flutter.ui',
        'ph': 'X',
        'pid': 1,
        'tid': 1,
        'ts': frame['ts'],
        'dur': frame['uiUs'],
      },
      {
        'name': 'Raster',
        'cat': 'flutter.raster',
        'ph': 'X',
        'pid': 1,
        'tid': 2,
        'ts': frame['rasterStart'],
        'dur': frame['rasterUs'],
      },
    ],
    for (final event in events)
      {
        'name': event['name'],
        'cat': 'watchto',
        'ph': 'i',
        's': 't',
        'pid': 1,
        'tid': 3,
        'ts': event['ts'],
        'args': event['args'],
      },
  ];
  final files = {
    'summary.json': const JsonEncoder.withIndent('  ').convert({
      ...metadata,
      'frameMetrics': summarizeFrames(frames),
      'droppedFrameSamples': data['droppedFrames'],
      'droppedEvents': data['droppedEvents'],
    }),
    'events.json': jsonEncode(events),
    'frames.json': jsonEncode(frames),
    'timeline.json': jsonEncode({
      'traceEvents': trace,
      'displayTimeUnit': 'ms',
    }),
    'README.txt':
        'Open timeline.json in Perfetto or a Chrome trace viewer.\n'
        'Capture bounded to five minutes, 40000 frames, 4000 events.\n'
        'Frame metrics are Flutter work times, not physical presentation.\n'
        'GPU utilization requires the optional Windows ETW helper.\n'
        'No microphone recording, signed URLs, credentials, room IDs or chat are collected.\n',
  };
  final root =
      Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path;
  final folder = await Directory('$root/Soul Watch/Diagnostics')
      .create(recursive: true);
  final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(
    RegExp(r'[:.]'),
    '-',
  );
  final file = File('${folder.path}/watchto-$stamp.zip');
  await file.writeAsBytes(diagnosticZip(files), flush: true);
  return file.path;
}
