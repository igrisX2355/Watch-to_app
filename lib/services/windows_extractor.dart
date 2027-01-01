import 'dart:async';
import 'dart:convert';
import 'dart:io';

class WindowsExtractor {
  Future<Process>? _starting;
  final _pending = <int, Completer<dynamic>>{};
  int _sequence = 0;

  Future<Process> _start() async {
    final folder = File(Platform.resolvedExecutable).parent.path;
    final process = await Process.start('$folder\\runtime\\bin\\java.exe', [
      '-Xmx256m',
      '-cp',
      '$folder\\extractor\\*',
      'app.watchto.watchto.ExtractorKt',
    ]);
    unawaited(process.stderr.drain<void>());
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            if (!line.startsWith('WATCHTO:')) return;
            final dynamic response;
            try {
              response = jsonDecode(line.substring(8));
            } on FormatException {
              process.kill();
              return;
            }
            if (response is! Map<String, dynamic> ||
                response['request'] is! int) {
              process.kill();
              return;
            }
            final pending = _pending.remove(response['request']);
            if (response['ok'] == true) {
              pending?.complete(response['data']);
            } else {
              final reason = response['error'];
              pending?.completeError(
                StateError(reason is String ? reason : 'INVALID_RESPONSE'),
              );
            }
          },
          onDone: () {
            _starting = null;
            for (final pending in _pending.values) {
              pending.completeError(StateError('RUNTIME'));
            }
            _pending.clear();
          },
          onError: (Object error) => process.kill(),
        );
    return process;
  }

  Future<dynamic> invoke(String method, Map<String, Object> args) async {
    if (_pending.length >= 12) throw StateError('RUNTIME');
    final startup = _starting ??= _start();
    final Process process;
    try {
      process = await startup;
    } catch (error) {
      if (_starting == startup) _starting = null;
      if (error is ProcessException) throw StateError('RUNTIME');
      rethrow;
    }
    if (_pending.length >= 12) throw StateError('RUNTIME');
    final request = ++_sequence;
    final result = Completer<dynamic>();
    _pending[request] = result;
    try {
      process.stdin.add(
        utf8.encode(
          '${jsonEncode({...args, 'request': request, 'method': method})}\n',
        ),
      );
      return await result.future.timeout(const Duration(seconds: 20));
    } on TimeoutException {
      if (_pending.length == 1 && method.startsWith('resolve')) process.kill();
      rethrow;
    } finally {
      _pending.remove(request);
    }
  }
}
