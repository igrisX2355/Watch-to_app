import 'dart:async';

import 'package:watchto/services/framework_client.dart' hide PlaybackState;
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/models/models.dart' hide PlaybackState;
import 'package:watchto/services/framework_client.dart' as api show PlaybackState;

class _PendingCommands extends _ChatFixture {
  final calls = <String>[];
  final pending = Completer<api.PlaybackState>();

  @override
  Stream<Map<String, dynamic>> watchRoom(String roomId) => const Stream.empty();

  @override
  Future<api.PlaybackState> commandPlayback(String roomId, {
    bool seek = false,
    double rate = 1, required String videoId, required int positionMs,
    required bool playing, required int expectedRevision,
  }) {
    calls.add(roomId);
    if (roomId == 'first') return pending.future;
    return Future.value(api.PlaybackState(videoId: videoId, positionMs: positionMs,
        playing: playing, pausedForPeer: false, revision: 1, serverTimeMs: 1));
  }
}

class _ChatFixture extends FrameworkClient {
  _ChatFixture() : super(baseUrl: 'https://fixture.invalid');
  final events = StreamController<Map<String, dynamic>>();
  final history = Completer<List<ServerChat>>();
  bool rejectReaction = false;

  @override
  Future<List<ServerChat>> chatHistory(String roomId) => history.future;

  @override
  Stream<Map<String, dynamic>> watchRoom(String roomId) => events.stream;

  @override
  Future<void> react(
    String roomId, {
    String? messageId,
    required String emoji,
    bool active = true,
  }) async {
    if (rejectReaction) throw StateError('Rejected');
  }
}

void main() {
  testWidgets('switching rooms retires pending host commands', (tester) async {
    final client = _PendingCommands();
    final state = AppState(client: client)..setDisplayName('Host');
    addTearDown(state.dispose);
    Room room(String id) => Room(id: id, code: 'ROOM', name: id, hostId: 'you',
        video: VideoItem.fromMap({'id': 'xgSpG8UmStk'}));
    final first = room('first');
    state.openRoom(first);
    state.togglePlayback();
    state.togglePlayback();
    await tester.pump();
    expect(client.calls, ['first']);
    final second = room('second');
    state.openRoom(second);
    state.togglePlayback();
    await tester.pump();
    expect(client.calls, ['first', 'second']);
    client.pending.complete(const api.PlaybackState(videoId: 'xgSpG8UmStk',
        positionMs: 5000, playing: false, pausedForPeer: false, revision: 7, serverTimeMs: 2));
    await tester.pump();
    expect(client.calls, ['first', 'second']);
    expect(first.playbackRevision, 0);
    expect(second.playbackRevision, 1);
  });

  VideoItem vid(String id) => VideoItem(
    id: id,
    title: 'Video $id',
    channel: 'c',
    durationSec: 100,
    posterSeed: id,
  );

  testWidgets('chat restores quotes and ignores local reaction echoes', (
    tester,
  ) async {
    final client = _ChatFixture();
    addTearDown(client.events.close);
    final state = AppState(client: client);
    final effects=<Expression>[];
    state.expressions.listen(effects.add);
    addTearDown(state.dispose);
    final room = Room(
      id: 'room',
      code: 'DEMO',
      name: 'Room',
      hostId: 'you',
      video: vid('first'),
    );
    state.openRoom(room);
    Map<String, dynamic> chat(String id, [String? parent]) => {
      'id': id,
      'sender_id': 'guest',
      'sender_name': 'Guest',
      'sender_avatar': 'seed',
      'body': id,
      'created_at': '2026-12-26T00:00:00Z',
      'reply_to': parent,
    };
    client.history.complete([
      ServerChat.fromJson(chat('original')),
      ServerChat.fromJson(chat('reply', 'original')),
    ]);
    await tester.pump();
    final original = room.messages.first;
    expect(effects,isEmpty);
    expect(room.messages.every((message) => !message.showBarrage), isTrue);
    expect(room.messages.last.replyTo, same(original));
    client.events.add({'type': 'chat', 'data': chat('live', 'original')});
    await tester.pump();
    expect(room.messages.last.text, 'live');
    expect(room.messages.last.showBarrage, isTrue);
    expect(room.messages.last.replyTo, same(original));
    void react(String actor, {bool active = true}) => client.events.add({
      'type': 'reaction',
      'data': {'identity_id': actor, 'emoji': '💜', 'message_id': 'original', 'active': active},
    });
    state.toggleReaction(original, '💜');
    react('you');
    react('guest');
    await tester.pump();
    expect(original.reactions['💜'], {'you', 'guest'});
    react('guest');
    await tester.pump();
    expect(original.reactions['💜'], {'you', 'guest'});
    react('guest', active: false);
    await tester.pump();
    expect(original.reactions['💜'], {'you'});
    expect(effects.where((event)=>event.emoji=='💜').map((event)=>event.actor),unorderedEquals(['you','guest']));
  });

  testWidgets('rejected toggles undo only local changes and clear notice', (
    tester,
  ) async {
    final client = _ChatFixture()..rejectReaction = true;
    addTearDown(client.events.close);
    final state = AppState(client: client);
    final effects=<Expression>[];
    state.expressions.listen(effects.add);
    addTearDown(state.dispose);
    final room = Room(
      id: 'room',
      code: 'DEMO',
      name: 'Room',
      hostId: 'you',
      video: vid('first'),
    );
    state.openRoom(room);
    final message = ChatMessage(
      id: 'original',
      authorId: 'guest',
      authorName: 'Guest',
      avatarSeed: 'seed',
      text: 'hello',
      time: DateTime.now(),
    );
    room.messages.add(message);
    message.reactions['💜'] = {'guest'};
    final add = state.toggleReaction(message, '💜');
    expect(message.reactions['💜'], {'guest', 'you'});
    await add;
    expect(message.reactions['💜'], {'guest'});
    expect(state.reactionFailed, isTrue);
    message.reactions['💜']!.add('you');
    await state.toggleReaction(message, '💜');
    expect(message.reactions['💜'], {'guest', 'you'});
    await tester.pump(const Duration(seconds: 3));
    expect(state.reactionFailed, isFalse);
    expect(effects,isEmpty);
  });

  testWidgets('mock playback pauses, resumes and advances the queue', (
    tester,
  ) async {
    final state = AppState();
    addTearDown(state.dispose);
    state.setDisplayName('Host');
    final room = Room(
      id: 'room',
      code: 'DEMO',
      name: 'Room',
      hostId: 'you',
      video: vid('first'),
    );
    state.openRoom(room);
    expect(state.enqueueVideo(vid('last')), isTrue);
    expect(state.enqueueVideo(vid('next'), next: true), isTrue);
    expect(state.enqueueVideo(vid('next')), isFalse);
    state.seekTo(98);
    state.togglePlayback();
    await tester.pump(const Duration(seconds: 1));
    expect(room.positionSec, 99);
    state.togglePlayback();
    await tester.pump(const Duration(seconds: 2));
    expect(room.positionSec, 99);
    state.togglePlayback();
    await tester.pump(const Duration(seconds: 1));
    expect(room.video.id, 'next');
    expect(room.positionSec, 0);
    expect(room.playing, isTrue);
    expect(room.queue.map((video) => video.id), ['last']);
    expect(state.activeRoom, same(room));
    state.leaveRoom();
    expect(state.user!.name, 'Host');
  });

  test('guests can browse but cannot change room playback or queue', () async {
    final state = AppState();
    addTearDown(state.dispose);
    state.setDisplayName('Meera');
    final room = Room(
      id: 'room',
      code: 'DEMO',
      name: 'Room',
      hostId: 'host',
      video: vid('first'),
    );
    state.openRoom(room);
    expect(await state.searchVideos('dune'), isNotEmpty);
    expect(state.enqueueVideo(vid('next')), isFalse);
    state.changeVideo(vid('next'), play: true);
    state.togglePlayback();
    expect(room.video.id, 'first');
    expect(room.playing, isFalse);
  });

  test('host player controls and in-room video switching', () async {
    final state = AppState();
    addTearDown(state.dispose);
    state.setDisplayName('Host');

    final room = await state.createRoom(
      video: vid('a'),
      name: 'Room',
      isPublic: true,
      locked: false,
      allowVoice: true,
    );
    state.openRoom(room);
    expect(state.isHost, true);

    state.setPlaybackRate(1.5);
    expect(room.rate, 1.5);

    state.toggleCaptions();
    expect(room.captionsOn, true);

    state.setQuality('720p');
    expect(room.quality, '720p');

    state.changeVideo(vid('b'));
    expect(room.video.id, 'b');
    expect(room.positionSec, 0);
    expect(room.isDormant, false);
  });

  test('leaving keeps the room on the server for the grace period', () async {
    final state = AppState();
    addTearDown(state.dispose);
    state.setDisplayName('Host');

    final room = await state.createRoom(
      video: vid('a'),
      name: 'Room',
      isPublic: true,
      locked: false,
      allowVoice: true,
    );
    state.openRoom(room);
    expect(room.isDormant, false);

    state.leaveRoom();
    expect(state.activeRoom, isNull);
    expect(room.isDormant, true);
    expect(
      state.rooms.any((r) => r.id == room.id),
      true,
      reason: 'dormant room stays listed',
    );
    expect(room.timeToClose.inMinutes, greaterThanOrEqualTo(14));

    state.openRoom(room);
    expect(room.isDormant, false);
  });

  test('catalog search returns matches', () async {
    final state = AppState();
    addTearDown(state.dispose);
    final results = await state.searchVideos('dune');
    expect(results.any((v) => v.title.toLowerCase().contains('dune')), true);
  });
}
