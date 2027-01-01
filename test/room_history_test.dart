import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/services/framework_client.dart';
import 'package:watchto/models/models.dart' hide PlaybackState;
import 'package:watchto/state/app_state.dart';

class HistoryClient extends FrameworkClient {
  HistoryClient() : super(baseUrl: 'https://fixture.invalid');
  final events = StreamController<Map<String, dynamic>>();
  final history = Completer<List<ServerChat>>();
  @override
  Stream<Map<String, dynamic>> watchRoom(String roomId) => events.stream;
  @override
  Future<List<ServerChat>> chatHistory(String roomId) => history.future;
}
void main() {
  testWidgets('late join restores more than 130 saved messages', (tester) async {
    final client=HistoryClient();
    final state=AppState(client:client);
    addTearDown(state.dispose);
    addTearDown(client.events.close);
    final room=Room(id:'room',code:'ROOM',name:'Room',hostId:'host',
      video:VideoItem.fromMap({'id':'xgSpG8UmStk'}));
    expect(room.preserveHistory,isTrue);
    state.openRoom(room);
    client.history.complete(List.generate(180,(index)=>ServerChat.fromJson({
      'id':'message-$index','sender_id':'host','sender_name':'Host','sender_avatar':'orbit',
      'body':'Message $index','created_at':DateTime.utc(2027).add(Duration(seconds:index)).toIso8601String(),
      'reply_to':null,
    })));
    await tester.pump();
    expect(room.messages.where((message)=>!message.isSystem),hasLength(180));
    expect(room.messages.first.text,'Message 0');
  });
}
