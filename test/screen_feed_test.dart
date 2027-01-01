import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/services/screen_feed.dart';
void main() {
  test('AVC header validates dimensions flags and packet bounds', () {
    final bytes=Uint8List(29);
    final data=ByteData.sublistView(bytes);
    data.setUint32(0,0x57544131); data.setUint16(4,1920); data.setUint16(6,1080);
    data.setInt64(8,123456); data.setInt32(16,7); data.setUint32(20,1);
    bytes.setRange(24,29,[0,0,0,1,0x65]);
    final unit=ScreenAccessUnit.parse(bytes)!;
    expect((unit.width,unit.height,unit.sentMs,unit.sequence),(1920,1080,123456,7));
    expect(unit.bytes,[0,0,0,1,0x65]);
    data.setUint32(20,0); expect(ScreenAccessUnit.parse(bytes),isNull);
    expect(ScreenAccessUnit.parse(Uint8List(2000001)),isNull);
  });
  test('loopback feed sends only the latest pending access unit and rejects other paths', () async {
    final feed=ScreenFeed(); await feed.open();
    final client=HttpClient();
    addTearDown(() async { client.close(force:true); await feed.close(); });
    for(var i=0;i<100;i++) { feed.offer(Uint8List.fromList([i])); }
    final denied=await (await client.getUrl(Uri.parse(feed.uri).replace(path:'/wrong'))).close();
    expect(denied.statusCode,404); await denied.drain<void>();
    final response=await (await client.getUrl(Uri.parse(feed.uri))).close();
    expect(response.headers.contentType!.mimeType,'video/h264');
    expect(await response.first.timeout(const Duration(seconds:2)),[99]);
  });
  test('closing during a write is safe and idempotent', () async {
    final feed=ScreenFeed(); await feed.open();
    final client=HttpClient();
    addTearDown(() => client.close(force:true));
    feed.offer(Uint8List(1500000));
    final response=await (await client.getUrl(Uri.parse(feed.uri))).close();
    final subscription=response.listen((_) {},onError:(_){ });
    subscription.pause();
    feed.offer(Uint8List(1500000));
    await feed.close();
    await feed.close();
    await subscription.cancel();
  });

}
