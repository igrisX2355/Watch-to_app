import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Bounded, allowlisted telemetry. Never accepts URLs, errors, or user content.
class DiagnosticCapture {
  DiagnosticCapture({this.frameLimit = 40000, this.eventLimit = 4000});
  final int frameLimit, eventLimit;
  final frames = ListQueue<Map<String, num>>();
  final events = ListQueue<Map<String, Object>>();
  int droppedFrames = 0, droppedEvents = 0;
  static const fields = {
    'phase',
    'category',
    'domain',
    'code',
    'element',
    'mode',
    'source',
    'connected',
    'mic',
    'inputMissing',
    'outputMissing',
    'voicePublisher',
    'inputState',
    'outputState',
    'inputError',
    'outputError',
    'inputStage',
    'outputStage',
    'inputCallbacks',
    'outputCallbacks',
    'inputLevel',
    'inputRate',
    'inputChannels',
    'inputFormat',
    'inputDefault',
    'outputDefault',
    'outputRate',
    'outputChannels',
    'outputFormat',
    'captureFrames',
    'sentFrames',
    'receivedFrames',
    'relayFailures',
    'probe',
    'durationUs',
    'status',
    'kind',
    'ready',
    'playing',
    'position',
    'buffered',
    'percent',
    'width',
    'height',
    'fps',
    'rendered',
    'dropped',
    'acquired',
    'skipped',
    'decoder',
    'first_frame_ms',
    'screen_decode_ms',
    'rssBytes',
    'cpuPercent',
    'refreshHz',
    'presentGapUs',
    'presentMaxGapUs',
    'copyMaxUs',
    'sequence',
    'rate',
    'channels',
    'format',
    'default',
    'callbacks',
    'level',
    'stage',
    'error',
    'error_domain',
    'error_code',
    'error_element',
  };
  static final _safe = RegExp(r'^[a-zA-Z0-9_. :/×…-]{0,100}$');

  void event(String name, int timestamp, Map<String, Object?> values) {
    final args = <String, Object>{};
    for (final entry in values.entries) {
      if (!fields.contains(entry.key)) continue;
      final value = entry.value;
      if (value is bool || value is num && value.isFinite) {
        args[entry.key] = value!;
      } else if (value is String &&
          _safe.hasMatch(value) &&
          !value.contains('://') &&
          !value.toLowerCase().contains('bearer')) {
        args[entry.key] = value;
      }
    }
    if (!_safe.hasMatch(name)) return;
    if (events.length == eventLimit) {
      events.removeFirst();
      droppedEvents++;
    }
    events.add({'name': name, 'ts': timestamp, 'args': args});
  }

  void frame({
    required int start,
    required int rasterStart,
    required int uiUs,
    required int rasterUs,
    required int spanUs,
    required int vsyncUs,
    required double refreshHz,
  }) {
    if (frames.length == frameLimit) {
      frames.removeFirst();
      droppedFrames++;
    }
    frames.add({
      'ts': start,
      'rasterStart': rasterStart,
      'uiUs': uiUs,
      'rasterUs': rasterUs,
      'spanUs': spanUs,
      'vsyncUs': vsyncUs,
      'refreshHz': refreshHz,
    });
  }

  Map<String, Object> snapshot() => {
    'frames': frames.toList(growable: false),
    'events': events.toList(growable: false),
    'droppedFrames': droppedFrames,
    'droppedEvents': droppedEvents,
  };
}

Map<String, Object> summarizeFrames(List<Map<String, num>> frames) {
  final result = <String, Object>{'samples': frames.length};
  if (frames.isEmpty) return result;
  for (final field in ['uiUs', 'rasterUs', 'spanUs', 'vsyncUs']) {
    final values = frames.map((f) => f[field]!).toList()..sort();
    num percentile(double p) =>
        values[math.max(0, (values.length * p).ceil() - 1)];
    result[field] = {
      'p50': percentile(.5),
      'p95': percentile(.95),
      'p99': percentile(.99),
    };
  }
  final late = frames
      .where(
        (f) => math.max(f['uiUs']!, f['rasterUs']!) > 1000000 / f['refreshHz']!,
      )
      .length;
  result['overBudgetPercent'] = late * 100 / frames.length;
  result['refreshRatesHz'] = frames.map((f) => f['refreshHz']).toSet().toList();
  result['over120HzBudgetPercent'] =
      frames
          .where((f) => math.max(f['uiUs']!, f['rasterUs']!) > 1000000 / 120)
          .length *
      100 /
      frames.length;
  result['note'] = 'Flutter UI/raster durations; not physical display presentation or media latency.';
  return result;
}

/// ZIP STORE writer: export runs in a worker isolate and needs no external tool.
Uint8List diagnosticZip(Map<String, String> files) {
  final out = BytesBuilder(copy: false), directory = BytesBuilder(copy: false);
  void u16(BytesBuilder b, int n) =>
      b.add((ByteData(2)..setUint16(0, n, Endian.little)).buffer.asUint8List());
  void u32(BytesBuilder b, int n) =>
      b.add((ByteData(4)..setUint32(0, n, Endian.little)).buffer.asUint8List());
  for (final file in files.entries) {
    final name = utf8.encode(file.key), data = utf8.encode(file.value);
    var crc = 0xffffffff;
    for (final byte in data) {
      crc ^= byte;
      for (var bit = 0; bit < 8; bit++) {
        crc = (crc >>> 1) ^ ((crc & 1) != 0 ? 0xedb88320 : 0);
      }
    }
    crc = (crc ^ 0xffffffff) & 0xffffffff;
    final offset = out.length;
    u32(out, 0x04034b50);
    u16(out, 20);
    u16(out, 0x800);
    u16(out, 0);
    u16(out, 0);
    u16(out, 33);
    u32(out, crc);
    u32(out, data.length);
    u32(out, data.length);
    u16(out, name.length);
    u16(out, 0);
    out.add(name);
    out.add(data);
    u32(directory, 0x02014b50);
    u16(directory, 20);
    u16(directory, 20);
    u16(directory, 0x800);
    u16(directory, 0);
    u16(directory, 0);
    u16(directory, 33);
    u32(directory, crc);
    u32(directory, data.length);
    u32(directory, data.length);
    u16(directory, name.length);
    u16(directory, 0);
    u16(directory, 0);
    u16(directory, 0);
    u16(directory, 0);
    u32(directory, 0);
    u32(directory, offset);
    directory.add(name);
  }
  final start = out.length, size = directory.length;
  out.add(directory.takeBytes());
  u32(out, 0x06054b50);
  u16(out, 0);
  u16(out, 0);
  u16(out, files.length);
  u16(out, files.length);
  u32(out, size);
  u32(out, start);
  u16(out, 0);
  return out.takeBytes();
}
