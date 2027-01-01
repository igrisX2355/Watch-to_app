import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/io.dart';

class ApiConfig {
  static const baseUrl = String.fromEnvironment('WATCHTO_API_URL');
}

class ApiException implements Exception {
  const ApiException(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => 'ApiException($status): $message';
}

class GuestIdentity {
  const GuestIdentity({
    required this.id,
    required this.displayName,
    required this.avatar,
    required this.friendCode,
  });
  final String id;
  final String displayName;
  final String avatar;
  final String friendCode;

  factory GuestIdentity.fromJson(Map<String, dynamic> json) => GuestIdentity(
    id: json['id'] as String,
    displayName: json['display_name'] as String,
    avatar: json['avatar'] as String,
    friendCode: json['friend_code'] as String,
  );
}

class ServerRoom {
  const ServerRoom({
    required this.id,
    required this.invite,
    required this.name,
    required this.hostId,
    required this.createdAt,
    required this.sharing,
    this.preserveHistory = true,
  });
  final String id;
  final String invite;
  final String name;
  final String hostId;
  final DateTime createdAt;
  final String sharing;
  final bool preserveHistory;

  factory ServerRoom.fromJson(Map<String, dynamic> json) => ServerRoom(
    id: json['id'] as String,
    invite: json['invite'] as String,
    name: json['name'] as String,
    hostId: json['host_id'] as String,
    preserveHistory: json['preserve_history'] as bool? ?? true,
    createdAt: DateTime.parse(json['created_at'] as String),
    sharing: (json['sharing'] as Map<String, dynamic>)['status'] as String,
  );
}

class PlaybackState {
  const PlaybackState({
    required this.videoId,
    required this.positionMs,
    required this.playing,
    required this.pausedForPeer,
    required this.revision,
    required this.serverTimeMs,
    this.executeAtMs = 0,
    this.mediaGeneration = 0,
    this.rate,
  });
  final String? videoId;
  final int positionMs;
  final bool playing;
  final bool pausedForPeer;
  final int revision;
  final int serverTimeMs;
  final int executeAtMs;
  final int mediaGeneration;
  final double? rate;

  int get anchorMs => max(serverTimeMs, executeAtMs);

  int positionAt(int? serverNow) {
    if (!playing || serverNow == null) return positionMs;
    final elapsed = (serverNow - anchorMs).clamp(0, 10000);
    return positionMs + (elapsed * (rate ?? 1)).round();
  }

  static const empty = PlaybackState(
    videoId: null,
    positionMs: 0,
    playing: false,
    pausedForPeer: false,
    revision: 0,
    serverTimeMs: 0,
  );

  factory PlaybackState.fromJson(Map<String, dynamic> json) => PlaybackState(
    videoId: json['video_id'] as String?,
    positionMs: (json['position_ms'] as num).toInt(),
    playing: json['playing'] as bool,
    pausedForPeer: json['paused_for_peer'] as bool,
    revision: (json['revision'] as num).toInt(),
    serverTimeMs: (json['server_time_ms'] as num).toInt(),
    executeAtMs: (json['execute_at_ms'] as num?)?.toInt() ?? 0,
    mediaGeneration: (json['media_generation'] as num?)?.toInt() ?? 0,
    rate: (json['rate'] as num?)?.toDouble(),
  );
}

class ServerChat {
  const ServerChat({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.senderAvatar,
    required this.body,
    required this.createdAt,
    this.replyTo,
    this.reactions = const {},
  });
  final String id;
  final String senderId;
  final String senderName;
  final String senderAvatar;
  final String body;
  final DateTime createdAt;
  final String? replyTo;
  final Map<String,Set<String>> reactions;

  factory ServerChat.fromJson(Map<String, dynamic> json) => ServerChat(
    id: json['id'] as String,
    senderId: json['sender_id'] as String,
    senderName: json['sender_name'] as String,
    senderAvatar: json['sender_avatar'] as String,
    body: json['body'] as String,
    createdAt: DateTime.parse(json['created_at'] as String),
    replyTo: json['reply_to'] as String?,
    reactions: {for(final entry in (json['reactions'] as Map? ?? {}).entries) entry.key as String: Set<String>.from(entry.value as List)},
  );
}

class FriendRequest {
  const FriendRequest({
    required this.id,
    required this.from,
    required this.to,
    required this.status,
    required this.createdAt,
  });
  final String id;
  final String from;
  final String to;
  final String status;
  final DateTime createdAt;

  factory FriendRequest.fromJson(Map<String, dynamic> json) => FriendRequest(
    id: json['id'] as String,
    from: json['from'] as String,
    to: json['to'] as String,
    status: json['status'] as String,
    createdAt: DateTime.parse(json['created_at'] as String),
  );
}

class FrameworkClient {
  FrameworkClient({String? baseUrl})
    : baseUrl = (baseUrl ?? ApiConfig.baseUrl).trim().replaceAll(
        RegExp(r'/+$'),
        '',
      );

  final String baseUrl;
  final _http = http.Client();
  void dispose() => _http.close();
  String? _token;
  String? userId;
  Future<Map<String,dynamic>> screen(String room)async=>await _send('POST','/api/rooms/$room/screen') as Map<String,dynamic>;
  String? get token => _token;
  void restoreToken(String? token) => _token = token;

  bool get configured => baseUrl.isNotEmpty;
  bool get hasSession => _token != null;

  Uri _uri(String path) => Uri.parse('$baseUrl$path');

  Map<String, String> _headers({bool json = false}) => {
    if (json) 'Content-Type': 'application/json',
    if (_token != null) 'Authorization': 'Bearer $_token',
  };

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    bool json = false,
    int expect = 200,
  }) async {
    final request = http.Request(method, _uri(path))
      ..headers.addAll(_headers(json: json));
    if (body != null) request.body = jsonEncode(body);
    final response = await _http.send(request).then(http.Response.fromStream)
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != expect) {
      throw ApiException(
        response.statusCode,
        response.body.isEmpty ? 'request failed' : response.body,
      );
    }
    if (response.statusCode == 204 || response.body.isEmpty) return null;
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  Future<GuestIdentity> createGuest({
    required String displayName,
    required String avatar,
  }) async {
    final json = await _send(
      'POST',
      '/api/identity',
      body: {'display_name': displayName, 'avatar': avatar},
      json: true,
    ) as List<dynamic>;
    _token = ((json[1] as Map<String, dynamic>)['token'] as String);
    return GuestIdentity.fromJson(json[0] as Map<String, dynamic>);
  }

  Future<GuestIdentity> currentGuest() async => GuestIdentity.fromJson(
    await _send('GET', '/api/identity') as Map<String, dynamic>,
  );

  Future<GuestIdentity> updateProfile({
    required String displayName,
    required String avatar,
  }) async {
    final json = await _send(
      'PATCH',
      '/api/identity',
      body: {'display_name': displayName, 'avatar': avatar},
      json: true,
    ) as Map<String, dynamic>;
    return GuestIdentity.fromJson(json);
  }

  Future<void> revokeSession() => _send('DELETE', '/api/identity', expect: 204);

  Future<ServerRoom> createRoom({required String name}) async =>
      ServerRoom.fromJson(
        await _send('POST', '/api/rooms', body: {'name': name}, json: true)
            as Map<String, dynamic>,
      );

  Future<Map<String,dynamic>> previewInvite(String invite) async {
    final result = await _send(
      'GET',
      '/api/rooms/by-invite/${Uri.encodeComponent(invite)}',
    ) as Map<String, dynamic>;
    return result;
  }

  Future<ServerRoom> resolveInvite(String invite) async => joinRoom((await previewInvite(invite))['room_id'] as String);

  Future<Map<String,dynamic>> roster(String room) async => await _send('GET','/api/rooms/$room/members') as Map<String,dynamic>;
  Future<void> moderate(String room,String member,String action) async {
    final kick=action=='remove';
    await _send(kick?'DELETE':'PATCH','/api/rooms/$room/members/$member',body:kick?null:action,json:!kick,expect:204);
  }
  Future<Map<String,dynamic>> relay(String room) async => await _send('GET','/api/rooms/$room/voice/relay') as Map<String,dynamic>;
  Future<void> voice(String room,bool muted,bool speaking) async {
    await _send('POST','/api/rooms/$room/voice',body:{'muted':muted,'speaking':speaking},json:true);
  }
  Future<List<Map<String,dynamic>>> contacts({bool recent=false}) async => (await _send('GET',recent?'/api/recent':'/api/friends') as List).cast<Map<String,dynamic>>();
  Future<Map<String,dynamic>> notifications() async => await _send('GET','/api/notifications') as Map<String,dynamic>;
  Future<void> inviteFriend(String room,String friend) async {
    await _send('POST','/api/friends/invite',body:{'friend_id':friend,'room_id':room},json:true);
  }
  Future<ServerRoom> acceptInvite(String id) async => ServerRoom.fromJson(await _send('POST','/api/notifications/$id/accept') as Map<String,dynamic>);

  Future<ServerRoom> joinRoom(String roomId) async => ServerRoom.fromJson(
    await _send('POST', '/api/rooms/$roomId/join') as Map<String, dynamic>,
  );

  Future<ServerRoom> roomSnapshot(String roomId) async => ServerRoom.fromJson(
    await _send('GET', '/api/rooms/$roomId') as Map<String, dynamic>,
  );

  Future<void> leaveRoom(String roomId) =>
      _send('POST', '/api/rooms/$roomId/leave', expect: 204);

  Future<void> closeRoom(String roomId) =>
      _send('DELETE', '/api/rooms/$roomId', expect: 204);

  Future<PlaybackState> playback(String roomId) async => PlaybackState.fromJson(
    await _send('GET', '/api/rooms/$roomId/playback') as Map<String, dynamic>,
  );

  Future<PlaybackState> commandPlayback(
    String roomId, {
    required String videoId,
    required int positionMs,
    required bool playing,
    required int expectedRevision,
    double rate = 1,
    bool seek = false,
  }) async {
    final json = await _send(
      'POST',
      '/api/rooms/$roomId/playback',
      body: {
        'video_id': videoId,
        'position_ms': positionMs,
        'playing': playing,
        'expected_revision': expectedRevision,
        'rate': rate,
        'seek': seek,
      },
      json: true,
    ) as Map<String, dynamic>;
    return PlaybackState.fromJson(json);
  }

  ({String room, int generation})? _roomSession;
  IOWebSocketChannel? _socket;

  void clearRoomStream() {
    _socket?.sink.close().ignore();
    _socket = null;
    _roomSession = null;
  }

  bool probe(String roomId, int sent) {
    final socket = _socket;
    if (socket == null || _roomSession?.room != roomId) return false;
    socket.sink.add(jsonEncode({'type': 'probe', 'sent': sent}));
    return true;
  }

  Future<void> reportHealth(String roomId, String state, {int? generation}) =>
      _send(
        'POST',
        '/api/rooms/$roomId/player-health',
        body: _roomSession?.room == roomId
            ? {
                'state': state,
                'media_generation': generation ?? _roomSession!.generation,
              }
            : state,
        json: true,
        expect: 204,
      );

  Future<void> setSharing(String roomId, Map<String, dynamic> sharing) =>
      _send('POST', '/api/rooms/$roomId/sharing', body: sharing, json: true);

  Future<ServerRoom> setPreserveHistory(String roomId, bool enabled) async =>
      ServerRoom.fromJson(await _send('PATCH', '/api/rooms/$roomId/settings',
        body: {'preserve_history': enabled}, json: true) as Map<String, dynamic>);

  Future<List<ServerChat>> chatHistory(String roomId) async {
    final list = await _send('GET', '/api/rooms/$roomId/chat') as List<dynamic>;
    return list
        .map((item) => ServerChat.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<ServerChat> sendChat(
    String roomId, {
    String? messageId,
    required String body,
    String? replyTo,
  }) async {
    final json = await _send(
      'POST',
      '/api/rooms/$roomId/chat',
      body: {
        'message_id': messageId ?? newMessageId(),
        'body': body,
        'reply_to': replyTo,
      },
      json: true,
    ) as Map<String, dynamic>;
    return ServerChat.fromJson(json);
  }

  Future<void> react(
    String roomId, {
    String? messageId,
    required String emoji,
    bool active = true,
  }) async {
    // A socket bootstrap/reconnect is independent of an authenticated HTTP intent.
    // Reuse the command ID if an acknowledgement is lost or the server is busy.
    final body = {
      'emoji': emoji == '❤' ? '❤️' : emoji,
      'message_id': messageId,
      'active': active,
      'command_id': newMessageId(),
    };
    for (var attempt = 0; ; attempt++) {
      try {
        await _send('POST', '/api/rooms/$roomId/reactions', body: body, json: true, expect: 204);
        return;
      } catch (failure) {
        final retryable = failure is TimeoutException || failure is http.ClientException ||
            failure is ApiException && [408,429,500,502,503,504].contains(failure.status);
        if (!retryable || attempt >= 2) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 250 << attempt));
      }
    }
  }

  Future<List<FriendRequest>> friendRequests() async {
    final list = await _send('GET', '/api/friends/request') as List<dynamic>;
    return list
        .map((item) => FriendRequest.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<FriendRequest> requestFriend(String friendCode) async =>
      FriendRequest.fromJson(
        await _send(
          'POST',
          '/api/friends/request',
          body: {'friend_code': friendCode},
          json: true,
        ) as Map<String, dynamic>,
      );

  Future<FriendRequest> resolveFriend(String id, String status) async =>
      FriendRequest.fromJson(
        await _send(
          'PATCH',
          '/api/friends/request/$id',
          body: {'status': status},
          json: true,
        ) as Map<String, dynamic>,
      );

  Future<int> serverTimeMs() async =>
      ((await _send('GET', '/api/time')
                  as Map<String, dynamic>)['server_time_ms']
              as num)
          .toInt();

  Future<void> foreground() =>
      _send('POST', '/api/usage/foreground', expect: 204);
  Future<void> background() =>
      _send('DELETE', '/api/usage/foreground', expect: 204);

  Stream<Map<String, dynamic>> watchRoom(String roomId) async* {
    const protocol = 'watchto.sync.v2';
    final channel = IOWebSocketChannel.connect(
      eventsUri(roomId),
      protocols: const [protocol],
      headers: {'Authorization': 'Bearer $_token'},
      pingInterval: const Duration(seconds: 10),
      connectTimeout: const Duration(seconds: 8),
    );
    _socket = channel;
    _roomSession = null;
    try {
      await channel.ready;
      if (_socket != channel) return;
      final versioned = channel.protocol == protocol;
      int? sequence;
      if (versioned) {
        channel.sink.add(jsonEncode({'type': 'resume'}));
      } else {
        _roomSession = null;
        yield {'type': 'connected'};
      }
      await for (final raw in channel.stream) {
        if (_socket != channel) return;
        final event = jsonDecode(raw as String) as Map<String, dynamic>;
        if (versioned) {
          if (event['type'] == 'connected') {
            if (sequence != null) return;
            sequence = event['seq'] as int;
          } else if (sequence == null) {
            return;
          } else if (event['type'] != 'probe') {
            final next = event['seq'] as int;
            if (next <= sequence) continue;
            if (next != sequence + 1) return;
            sequence = next;
          }
          final snapshot = switch (event['type']) {
            'connected' => event['playback'],
            'playback' => event['data'],
            _ => null,
          };
          if (snapshot case {'media_generation': int generation}) {
            _roomSession = (room: roomId, generation: generation);
          }
        }
        yield event;
      }
    } finally {
      if (_socket == channel) {
        _socket = null;
        _roomSession = null;
      }
      await channel.sink.close();
    }
  }

  Uri eventsUri(String roomId) {
    final host = baseUrl.replaceFirst(RegExp(r'^http'), 'ws');
    return Uri.parse('$host/api/rooms/$roomId/events');
  }

  String newMessageId() {
    final random=Random.secure();
    final bytes=List.generate(16,(_)=>random.nextInt(256));
    bytes[6]=(bytes[6]&15)|64;
    bytes[8]=(bytes[8]&63)|128;
    final hex=bytes.map((value)=>value.toRadixString(16).padLeft(2,'0')).join();
    return '${hex.substring(0,8)}-${hex.substring(8,12)}-${hex.substring(12,16)}-${hex.substring(16,20)}-${hex.substring(20)}';
  }
}
