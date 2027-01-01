import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/services/diagnostic_capture.dart';

void main() {
  test(
    'five minutes at 120 Hz stay bounded under sustained event pressure',
    () {
      final capture = DiagnosticCapture();
      for (var i = 0; i < 50000; i++) {
        capture.frame(
          start: i,
          rasterStart: i + 1,
          uiUs: 2000,
          rasterUs: i % 100 == 0 ? 12000 : 3000,
          spanUs: 6000,
          vsyncUs: 1000,
          refreshHz: 120,
        );
        capture.event('voice.input', i, {'callbacks': i, 'level': .5});
      }
      expect(capture.frames.length, 40000);
      expect(capture.events.length, 4000);
      expect(capture.droppedFrames, 10000);
      expect(capture.droppedEvents, 46000);
      expect(capture.frames.first['ts'], 10000);
      expect(capture.events.first['ts'], 46000);
      final summary = summarizeFrames(capture.frames.toList());
      expect(summary['overBudgetPercent'], 1);
      expect((summary['rasterUs'] as Map)['p95'], 3000);
      expect((summary['rasterUs'] as Map)['p99'], 3000);
    },
  );

  test('non-finite values and arbitrary raw errors cannot enter an export', () {
    final capture = DiagnosticCapture();
    capture.event('native.status', 1, {
      'level': double.nan,
      'durationUs': double.infinity,
      'error': 'device failed: https://private.invalid/?signed=secret',
      'code': 403,
      'category': 'UPSTREAM_DENIED',
      'chat': 'private message',
      'token': 'secret',
    });
    final encoded = jsonEncode(capture.snapshot());
    expect(encoded, isNot(contains('secret')));
    expect(encoded, isNot(contains('private')));
    expect(encoded, isNot(contains('durationUs')));
    expect((capture.events.single['args'] as Map), {
      'code': 403,
      'category': 'UPSTREAM_DENIED',
    });
  });

  test(
    'telemetry accepts only safe fields and retains bounded recent events',
    () {
      final capture = DiagnosticCapture(frameLimit: 2, eventLimit: 2);
      capture.event('error', 1, {
        'phase': 'start',
        'url': 'https://secret/?token=x',
        'room': 'private-room',
        'error': 'https://secret',
        'decoder': 'Bearer secret',
      });
      final json = jsonEncode(capture.snapshot());
      expect(json, isNot(contains('secret')));
      expect(json, isNot(contains('private-room')));
      capture.event('status', 2, {'code': 403});
      capture.event('status', 3, {'connected': true});
      expect(capture.events.length, 2);
      expect(capture.events.first['ts'], 2);
      expect(capture.droppedEvents, 1);
      for (var i = 0; i < 3; i++) {
        capture.frame(
          start: i,
          rasterStart: i + 1,
          uiUs: 8000 + i * 1000,
          rasterUs: 4000,
          spanUs: 12000,
          vsyncUs: 0,
          refreshHz: 120,
        );
      }
      expect(capture.frames.length, 2);
      expect(capture.droppedFrames, 1);
      final summary = summarizeFrames(capture.frames.toList());
      expect((summary['uiUs'] as Map)['p50'], 9000);
      expect((summary['uiUs'] as Map)['p99'], 10000);
      expect(summary['overBudgetPercent'], 100);
    },
  );

  test(
    'budget is assessed at observed refresh rate and empty traces are valid',
    () {
      expect(summarizeFrames([])['samples'], 0);
      final capture = DiagnosticCapture();
      capture.frame(
        start: 0,
        rasterStart: 10000,
        uiUs: 10000,
        rasterUs: 9000,
        spanUs: 20000,
        vsyncUs: 0,
        refreshHz: 60,
      );
      final summary = summarizeFrames(capture.frames.toList());
      expect(summary['overBudgetPercent'], 0);
      expect(summary['over120HzBudgetPercent'], 100);
    },
  );

  test('export is a readable ZIP with valid UTF8 names and CRCs', () async {
    final folder = await Directory.systemTemp.createTemp('diagnostic-zip-');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/capture.zip');
    await file.writeAsBytes(
      diagnosticZip({
        'summary.json': '{"samples":0}',
        'timeline.json': '{"traceEvents":[]}',
        'readme.txt': 'test × export',
      }),
    );
    final result = await Process.run(
      Platform.isWindows ? 'python' : 'python3',
      [
        '-c',
        'import zipfile,sys; z=zipfile.ZipFile(sys.argv[1]); assert z.testzip() is None; assert z.read("summary.json") == b\'{"samples":0}\'; assert len(z.namelist()) == 3',
        file.path,
      ],
    );
    expect(result.exitCode, 0, reason: result.stderr.toString());
  });
}
