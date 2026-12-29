import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/services/framework_client.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/state/app_state.dart';

class ReactionApi extends FrameworkClient {
  ReactionApi() : super(baseUrl: 'https://reaction.example');
  final requests = <({String? message, String emoji, bool active, Completer<void> done})>[];
  final events = StreamController<Map<String, dynamic>>.broadcast(sync: true);

  @override
  Stream<Map<String, dynamic>> watchRoom(String roomId) => events.stream;

  @override
  Future<List<ServerChat>> chatHistory(String roomId) async => [];

  @override
  void dispose() {
    events.close();
    super.dispose();
  }

  @override
  Future<void> react(String roomId, {String? messageId, required String emoji, bool active = true}) {
    final done = Completer<void>();
    requests.add((message: messageId, emoji: emoji, active: active, done: done));
    return done.future;
  }
}

class ReactionState extends AppState {
  ReactionState(ReactionApi api) : super(client: api);
  bool online = false;
  @override
  bool get remote => online;

  void confirm(ChatMessage pending, ChatMessage confirmed) {
    final messages = activeRoom!.messages;
    messages[messages.indexOf(pending)] = confirmed;
    notifyListeners();
  }
}

void main() {
  late ReactionApi api;
  late ReactionState state;
  late Room room;
  late ChatMessage message;
  const messageId = 'b7ae9874-3d91-4e08-8cfe-1fe05ad883c7';

  ChatMessage sample(String id) => ChatMessage(id: id, authorId: 'you',
      authorName: 'You', avatarSeed: 'you', text: 'Hello stars',
      time: DateTime(2026), isOwn: true);

  void setup({bool online = true, bool pending = false, bool listen = false}) {
    SharedPreferences.setMockInitialValues({});
    api = ReactionApi();
    state = ReactionState(api);
    state.online = listen;
    room = MockService().featuredRoom();
    message = sample(pending ? 'pending-$messageId' : messageId);
    room.messages.clear();
    room.messages.add(message);
    state.openRoom(room);
    state.online = online;
    addTearDown(() {
      state.dispose();
      for (final request in api.requests) {
        if (!request.done.isCompleted) request.done.complete();
      }
    });
  }

  testWidgets('configured backend never receives local-only reactions', (tester) async {
    setup(online: false);
    final toggling = state.toggleReaction(message, '💜');
    await tester.pump();
    expect(api.requests, isEmpty);
    await toggling;
    expect(message.reactions['💜'], contains('you'));
  });

  testWidgets('rapid removal survives an older failed addition', (tester) async {
    setup();
    final adding = state.toggleReaction(message, '🔥');
    final removing = state.toggleReaction(message, '🔥');
    expect(api.requests, hasLength(1));
    api.requests.first.done.completeError(const ApiException(503, 'busy'));
    await tester.pump();
    await adding;
    await removing;
    expect(message.reactions['🔥'], isNull);
    expect(state.reactionFailed, isFalse);
  });

  testWidgets('newer addition is retried rather than rolled back by stale failure', (tester) async {
    setup();
    final first = state.toggleReaction(message, '🔥');
    final second = state.toggleReaction(message, '🔥');
    final third = state.toggleReaction(message, '🔥');
    expect(api.requests, hasLength(1));
    api.requests.first.done.completeError(const ApiException(503, 'busy'));
    await tester.pump();
    expect(api.requests, hasLength(2));
    expect(api.requests.last.active, isTrue);
    api.requests.last.done.complete();
    await tester.pump();
    await Future.wait([first, second, third]);
    expect(message.reactions['🔥'], contains('you'));
    expect(state.reactionFailed, isFalse);
  });

  testWidgets('pending reaction waits for stored message acknowledgement', (tester) async {
    setup(pending: true);
    final toggling = state.toggleReaction(message, '💜');
    await tester.pump(const Duration(milliseconds: 25));
    expect(api.requests, isEmpty);
    final confirmed = sample(messageId);
    state.confirm(message, confirmed);
    await tester.pump(const Duration(milliseconds: 100));
    expect(api.requests.single.message, messageId);
    api.requests.single.done.complete();
    await tester.pump();
    await toggling;
    expect(confirmed.reactions['💜'], contains('you'));
  });

  testWidgets('different emoji requests remain independent', (tester) async {
    setup();
    final first = state.toggleReaction(message, '🔥');
    final second = state.toggleReaction(message, '💜');
    expect(api.requests, hasLength(2));
    for (final request in api.requests) {
      request.done.complete();
    }
    await tester.pump();
    await Future.wait([first, second]);
    expect(message.reactions.keys, containsAll(['🔥', '💜']));
  });

  testWidgets('chat replacement during delivery retains the latest desired reaction', (tester) async {
    setup();
    final toggling = state.toggleReaction(message, '💜');
    final restored = sample(messageId);
    state.confirm(message, restored);
    api.requests.single.done.complete();
    await tester.pump();
    await toggling;
    expect(restored.reactions['💜'], contains('you'));
  });

  testWidgets('late failure from previous room cannot set current room error', (tester) async {
    setup();
    final toggling = state.toggleReaction(message, '🔥');
    state.online = false;
    state.openRoom(MockService().featuredRoom());
    api.requests.single.done.completeError(const ApiException(403, 'left room'));
    await tester.pump();
    await toggling;
    expect(state.reactionFailed, isFalse);
  });

  testWidgets('only the latest failed intent rolls back and reports failure', (tester) async {
    setup();
    final toggling = state.toggleReaction(message, '🔥');
    api.requests.single.done.completeError(const ApiException(503, 'busy'));
    await tester.pump();
    await toggling;
    expect(message.reactions['🔥'], isNull);
    expect(state.reactionFailed, isTrue);
    await tester.pump(const Duration(seconds: 3));
    expect(state.reactionFailed, isFalse);
  });

  testWidgets('unacknowledged message reaction expires without sending a pending ID', (tester) async {
    setup(pending: true);
    final toggling = state.toggleReaction(message, '💜');
    for (var tick = 0; tick < 101; tick++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await toggling;
    expect(api.requests, isEmpty);
    expect(message.reactions['💜'], isNull);
    expect(state.reactionFailed, isTrue);
  });

  testWidgets('pending reaction cancellation sends nothing after acknowledgement', (tester) async {
    setup(pending: true);
    final first = state.toggleReaction(message, '💜');
    final second = state.toggleReaction(message, '💜');
    state.confirm(message, sample(messageId));
    await tester.pump(const Duration(milliseconds: 100));
    await Future.wait([first, second]);
    expect(api.requests, isEmpty);
  });

  testWidgets('duplicate and delayed reaction commands do not resurrect removal', (tester) async {
    setup(listen: true);
    void event(bool active, String command) => api.events.add({
      'type': 'reaction',
      'data': {'identity_id': 'peer', 'message_id': messageId,
        'emoji': '🔥', 'active': active, 'command_id': command},
    });
    event(true, 'addition');
    event(true, 'addition');
    expect(message.reactions['🔥'], {'peer'});
    event(false, 'removal');
    event(true, 'addition');
    expect(message.reactions['🔥'], isNull);
    api.events.add({'type': 'reaction', 'data': {'identity_id': 'peer',
      'message_id': messageId, 'emoji': '🔥', 'active': 'bad'}});
    expect(message.reactions['🔥'], isNull);
    await tester.pump();
  });
}
