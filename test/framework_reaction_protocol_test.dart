import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/services/framework_client.dart';

void main() {
  test('message reactions carry explicit intent before room stream bootstrap', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final bodies = <Map<String,dynamic>>[];
    server.listen((request) async {
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map<String,dynamic>;
      bodies.add(body);
      request.response.statusCode = body['active'] is bool && body['command_id'] is String ? 204 : 422;
      await request.response.close();
    });
    final api = FrameworkClient(baseUrl: 'http://127.0.0.1:${server.port}');
    addTearDown(() async { api.dispose(); await server.close(force:true); });
    await api.react('room', messageId:'message', emoji:'💜');
    api.clearRoomStream();
    await api.react('room', messageId:'message', emoji:'💜', active:false);
    expect(bodies.map((body)=>body['active']), [true,false]);
    expect(bodies.map((body)=>body['command_id']).toSet(), hasLength(2));
  });

  test('temporary failure retries the same idempotent reaction command', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final bodies = <Map<String,dynamic>>[];
    server.listen((request) async {
      bodies.add(jsonDecode(await utf8.decoder.bind(request).join()) as Map<String,dynamic>);
      request.response.statusCode = bodies.length == 1 ? 503 : 204;
      await request.response.close();
    });
    final api = FrameworkClient(baseUrl:'http://127.0.0.1:${server.port}');
    addTearDown(() async { api.dispose(); await server.close(force:true); });
    await api.react('room', messageId:'message', emoji:'🔥');
    expect(bodies, hasLength(2));
    expect(bodies.first, bodies.last);
  });
}
