import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Wire header for independent AVC access units, shared with ScreenPacket.kt.
class ScreenAccessUnit {
  ScreenAccessUnit(this.width, this.height, this.sentMs, this.sequence, this.bytes);
  final int width, height, sentMs, sequence;
  final Uint8List bytes;
  static ScreenAccessUnit? parse(Uint8List packet) {
    if (packet.length <= 24 || packet.length > 2000000) return null;
    final data = ByteData.sublistView(packet);
    if (data.getUint32(0) != 0x57544131 || data.getUint32(20) != 1) return null;
    final width = data.getUint16(4), height = data.getUint16(6);
    if (width < 1 || width > 4096 || height < 1 || height > 4096) return null;
    return ScreenAccessUnit(width, height, data.getInt64(8), data.getInt32(16), Uint8List.sublistView(packet, 24));
  }
}

/// A bounded local bridge into the bundled Windows hardware decoder.
/// There is at most one pending access unit, even if the decoder stops reading.
class ScreenFeed {
  HttpServer? _server;
  HttpResponse? _output;
  Uint8List? _latest;
  bool _writing = false, _closed = false;
  late String uri;
  Future<void> open() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    if (_closed) { await server.close(force: true); return; }
    _server = server;
    final random = Random.secure();
    final path = '/'+base64Url.encode(List.generate(24, (_) => random.nextInt(256)))+'.h264';
    uri = 'http://127.0.0.1:'+server.port.toString()+path;
    server.listen((request) {
      if (_closed || request.method != 'GET' || request.uri.path != path) {
        request.response.statusCode = HttpStatus.notFound;
        request.response.close().ignore();
        return;
      }
      _output?.close().ignore();
      _output = request.response;
      request.response.bufferOutput = false;
      request.response.headers.contentType = ContentType('video', 'h264');
      request.response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      request.response.done.catchError((_) {}).whenComplete(() {
        if (identical(_output, request.response)) _output = null;
      });
      _flush();
    });
  }
  void offer(Uint8List bytes) {
    if (_closed) return;
    _latest = bytes;
    _flush();
  }
  Future<void> _flush() async {
    if (_writing || _output == null || _latest == null || _closed) return;
    _writing = true;
    final output = _output!;
    try {
      while (!_closed && identical(output, _output) && _latest != null) {
        final bytes = _latest!; _latest = null;
        output.add(bytes);
        await output.flush().timeout(const Duration(milliseconds: 150));
      }
    } catch (_) {
      if (identical(_output, output)) _output = null;
      output.close().ignore();
    } finally {
      _writing = false;
      if (!_closed && _output != null && _latest != null) scheduleMicrotask(_flush);
    }
  }
  Future<void> close() async {
    _closed = true; _latest = null;
    _output?.close().ignore(); _output = null;
    await _server?.close(force: true); _server = null;
  }
}
