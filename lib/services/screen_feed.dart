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
        _closeResponse(request.response);
        return;
      }
      _closeResponse(_output);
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
      _closeResponse(output);
    } finally {
      _writing = false;
      if (!identical(output, _output)) _closeResponse(output);
      if (!_closed && _output != null && _latest != null) scheduleMicrotask(_flush);
    }
  }
  void _closeResponse(HttpResponse? response) {
    if (response == null) return;
    // Windows may still bind the sink to the pending flush. A replaced
    // response is closed again after that write; shutdown also closes sockets.
    try { response.close().ignore(); } on StateError { /* flush still owns it */ }
  }
  Future<void> close() async {
    _closed = true; _latest = null;
    _closeResponse(_output); _output = null;
    await _server?.close(force: true); _server = null;
  }
}
