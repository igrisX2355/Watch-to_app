import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/services/framework_client.dart';
void main() {
  test('history setting defaults on and sends explicit host preference', () async {
    final json = <String,dynamic>{'id':'room','invite':'ROOM','name':'Room',
      'host_id':'host','created_at':'2027-01-01T00:00:00Z','sharing':{'status':'stopped'}};
    expect(ServerRoom.fromJson(json).preserveHistory, isTrue);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      expect(request.method, 'PATCH');
      expect(request.uri.path, '/api/rooms/room/settings');
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      expect(body['preserve_history'], isFalse);
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({...json, 'preserve_history':false}));
      await request.response.close();
    });
    final api=FrameworkClient(baseUrl:'http://127.0.0.1:${server.port}');
    addTearDown(() async { api.dispose(); await server.close(force:true); });
    expect((await api.setPreserveHistory('room',false)).preserveHistory,isFalse);
  });
}
