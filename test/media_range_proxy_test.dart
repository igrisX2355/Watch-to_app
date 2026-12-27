import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/services/media_range_proxy.dart';

void main() {
  late HttpServer server;
  late HttpClient client;
  late MediaRangeProxy proxy;
  late List<String> logs;
  late List<String> requests;
  const length = 262150;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    client = HttpClient();
    logs = [];
    requests = [];
    final base = 'http://127.0.0.1:${server.port}';
    proxy = await MediaRangeProxy.start(
      '$base/v?sig=A%2FB&token=private',
      '$base/a',
      log: logs.add,
    );
  });

  tearDown(() async {
    client.close(force: true);
    proxy.close();
    await server.close(force: true);
  });

  Future<HttpClientResponse> fetch(String url, String range) async {
    final request = await client.getUrl(Uri.parse(url));
    request.headers.set('Range', range);
    return request.close();
  }

  test('bounds open-ended ranges, retries at the same offset and accepts a short EOF', () async {
    server.listen((request) async {
      expect(request.uri.toString(), '/v?sig=A%2FB&token=private');
      expect(request.headers.value('origin'), 'https://www.youtube.com');
      expect(request.headers.value('referer'), 'https://www.youtube.com/');
      final range = request.headers.value('range')!;
      requests.add(range);
      final response = request.response;
      if (requests.length == 2) {
        response.statusCode = 503;
      } else {
        final bounds = range.substring(6).split('-').map(int.parse).toList();
        final start = bounds.first;
        final last = min(length - 1, bounds.last);
        response.statusCode = 206;
        response.headers.set('Content-Range', 'bytes $start-$last/$length');
        response.add(
          List.generate(last - start + 1, (index) => (start + index) % 256),
        );
      }
      await response.close();
    });
    final response = await fetch(proxy.urls.first, 'bytes=2-');
    expect(response.statusCode, 206);
    expect(response.headers.value('content-range'), 'bytes 2-262149/262150');
    final bytes = await response.expand((chunk) => chunk).toList();
    expect(bytes.length, length - 2);
    expect(bytes.sublist(bytes.length - 5), [1, 2, 3, 4, 5]);
    expect(requests, [
      'bytes=2-65537',
      'bytes=65538-262149',
      'bytes=65538-262149',
    ]);
    final seek = await fetch(proxy.urls.first, 'bytes=262147-');
    expect(await seek.expand((chunk) => chunk).toList(), [3, 4, 5]);
    expect(logs.join(), isNot(contains('private')));
    expect(proxy.failure, isNull);
  });

  test('continues a short 206 response from the actual next byte', () async {
    server.listen((request) {
      requests.add(request.headers.value('range')!);
      final start = requests.length == 1 ? 2 : 5;
      request.response
        ..statusCode = 206
        ..headers.set('Content-Range', 'bytes $start-${start + 2}/10')
        ..add([start, start + 1, start + 2])
        ..close();
    });
    final response = await fetch(proxy.urls.first, 'bytes=2-7');
    expect(response.statusCode, 206);
    expect(await response.expand((chunk) => chunk).toList(), [
      2,
      3,
      4,
      5,
      6,
      7,
    ]);
    expect(requests, ['bytes=2-7', 'bytes=5-7']);
    expect(proxy.failure, isNull);
  });

  test('pipelines video ranges in order across a delayed short 206', () async {
    const first = 65536;
    const block = 1024 * 1024;
    const total = first + 2 * block;
    final secondStarted = Completer<void>();
    var overlapped = false;
    server.listen((request) async {
      final range = request.headers.value('range')!;
      requests.add(range);
      final bounds = range.substring(6).split('-').map(int.parse).toList();
      final start = bounds.first;
      var end = min(bounds.last, total - 1);
      if (start == first) {
        await secondStarted.future.timeout(
          const Duration(seconds: 1),
          onTimeout: () {},
        );
        overlapped = secondStarted.isCompleted;
        end = start + 1023;
      } else if (start == first + block) {
        secondStarted.complete();
      }
      request.response
        ..statusCode = 206
        ..headers.set('Content-Range', 'bytes $start-$end/$total')
        ..add(List.filled(end - start + 1, start ~/ 1024 % 255))
        ..close();
    });
    final response = await fetch(proxy.urls.first, 'bytes=0-');
    final bytes = await response.expand((chunk) => chunk).toList();
    expect(overlapped, isTrue);
    expect(bytes, hasLength(total));
    expect(bytes[first], 64);
    expect(bytes[first + 1024], 65);
    expect(bytes[first + block], (first + block) ~/ 1024 % 255);
    expect(requests, hasLength(4));
    expect(proxy.failure, isNull);
  });

  test(
    'rejects offset mismatch, malformed ranges and unknown routes',
    () async {
      server.listen((request) {
        expect(request.uri.path, '/a');
        request.response
          ..statusCode = 206
          ..headers.set('Content-Range', 'bytes 0-2/10')
          ..add([1, 2, 3])
          ..close();
      });
      expect((await fetch('${proxy.urls.last}x', 'bytes=1-3')).statusCode, 404);
      expect((await fetch(proxy.urls.last, 'bytes=9-2')).statusCode, 416);
      expect((await fetch(proxy.urls.last, 'bytes=1-3')).statusCode, 502);
      expect(proxy.failure, 598);
    },
  );

  test(
    'denied requests are not retried or converted into decoder errors',
    () async {
      server.listen((request) {
        requests.add(request.uri.path);
        request.response
          ..statusCode = 403
          ..close();
      });
      final response = await fetch(proxy.urls.first, 'bytes=0-');
      expect(response.statusCode, 403);
      expect(proxy.failure, 403);
      expect(requests, ['/v']);
      expect(logs.join(), isNot(contains('private')));
    },
  );

  test('releasing a source cancels in-flight work without retry or delivery failure', () async {
    final started = Completer<void>();
    server.listen((request) {
      requests.add(request.uri.path);
      started.complete();
    });
    final pending = expectLater(
      fetch(proxy.urls.first, 'bytes=0-'),
      throwsA(isA<IOException>()),
    );
    await started.future;
    proxy.close();
    await pending;
    expect(requests, ['/v']);
    expect(proxy.failure, isNull);
  });
}
