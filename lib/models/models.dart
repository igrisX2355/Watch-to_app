import 'package:flutter/material.dart';

enum Role { host, leader, member, guest }

enum VoiceState { muted, live, deafened, connecting }

enum SyncState { inSync, buffering, drift }

enum ConnectionStatus { connecting, connected, reconnecting, offline }

class AppUser {
  AppUser({required this.id, required this.name, required this.avatarSeed});

  final String id;
  String name;
  final String avatarSeed;
}

class Participant {
  Participant({
    required this.id,
    required this.name,
    required this.avatarSeed,
    required this.role,
    this.isYou = false,
    this.voiceState = VoiceState.muted,
    this.speaking = false,
    this.sync = SyncState.inSync,
  });

  final String id;
  final String name;
  final String avatarSeed;
  Role role;
  bool isYou;
  VoiceState voiceState;
  bool speaking;
  bool blocked = false;
  bool online = true;
  double level = 0;
  SyncState sync;

  bool get isHost => role == Role.host;
}

class VideoItem {
  const VideoItem({
    required this.id,
    required this.title,
    required this.channel,
    required this.durationSec,
    required this.posterSeed,
    this.viewers = 0,
    this.isLive = false,
    this.thumbnail = '',
    this.fromYouTube = false,
    this.streamUrl = '',
  });

  final String id;
  final String title;
  final String channel;
  final int durationSec;
  final String posterSeed;
  final int viewers;
  final bool isLive;
  final bool fromYouTube;

  /// Remote thumbnail (e.g. a YouTube still from RustyPipe). Empty when only
  /// the gradient [PosterArt] fallback should be shown.
  final String thumbnail;

  /// True when a real thumbnail is available to load over the poster art.
  bool get hasThumbnail => thumbnail.trim().isNotEmpty;

  /// Direct stream the native player can open (mp4/hls/…). Empty when there is
  /// no playable source yet.
  final String streamUrl;

  bool get isPlayable => streamUrl.trim().isNotEmpty;

  VideoItem copyWith({
    int? durationSec,
    String? streamUrl,
    String? thumbnail,
  }) => VideoItem(
    id: id,
    title: title,
    channel: channel,
    durationSec: durationSec ?? this.durationSec,
    posterSeed: posterSeed,
    viewers: viewers,
    isLive: isLive,
    thumbnail: thumbnail ?? this.thumbnail,
    fromYouTube: fromYouTube,
    streamUrl: streamUrl ?? this.streamUrl,
  );

  /// Create a [VideoItem] from a map returned by RustyPipe native core.
  factory VideoItem.fromMap(Map<String, dynamic> map) => VideoItem(
    id: map['id'] as String,
    title: map['title'] as String? ?? 'Unknown',
    channel: map['channel'] as String? ?? 'Unknown',
    durationSec: (map['durationSec'] as num?)?.toInt() ?? 0,
    posterSeed: map['id'] as String,
    thumbnail: map['thumbnail'] as String? ?? '',
    isLive: map['isLive'] as bool? ?? false,
    fromYouTube: map['fromYoutube'] as bool? ?? true,
  );
}

/// A single media stream exposed by the RustyPipe backend for a video.
class VideoStream {
  const VideoStream({
    required this.url,
    required this.quality,
    required this.mime,
    required this.itag,
    required this.hasAudio,
  });

  final String url;
  final String quality;
  final String mime;
  final int itag;
  final bool hasAudio;

  /// Container/codec family, derived from the mime string (mp4, webm, …).
  String get container {
    return mime.split(';').first.split('/').last;
  }
}

/// Full playback detail for a video, as returned by `GET /api/video/{id}`.
class VideoDetails {
  const VideoDetails({
    required this.id,
    required this.title,
    required this.channel,
    required this.durationSec,
    required this.thumbnail,
    this.hls,
    this.audioUrl,
    this.streams = const [],
    this.expiresIn = 0,
  });

  final String id;
  final String title;
  final String channel;
  final int durationSec;
  final String thumbnail;
  final String? hls;
  final String? audioUrl;
  final List<VideoStream> streams;
  final int expiresIn;

  bool get hasHls => hls != null && hls!.trim().isNotEmpty;

  /// Distinct render qualities, highest first (e.g. 1080p, 720p, 480p).
  List<String> get qualities {
    final seen = <String>{};
    final out = <String>[];
    for (final s in streams) {
      if (s.quality.isEmpty) continue;
      if (seen.add(s.quality)) out.add(s.quality);
    }
    out.sort((a, b) {
      final na = int.tryParse(a.split('p').first) ?? 0;
      final nb = int.tryParse(b.split('p').first) ?? 0;
      return nb.compareTo(na);
    });
    return out;
  }
}

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.avatarSeed,
    required this.text,
    required this.time,
    this.isSystem = false,
    this.isOwn = false,
    this.showBarrage = false,
    this.replyTo,
  });

  final String id;
  final String authorId;
  final String authorName;
  final String avatarSeed;
  final String text;
  final DateTime time;
  final bool isSystem;
  final bool isOwn;
  final bool showBarrage;
  final ChatMessage? replyTo;
  final Map<String, Set<String>> reactions = {};
}

class Room {
  Room({
    required this.id,
    required this.code,
    required this.name,
    required this.hostId,
    required this.video,
    this.isPublic = false,
    this.locked = false,
    this.allowVoice = true,
    this.preserveHistory = true,
    this.playing = false,
    int positionSec = 0,
    int? positionMs,
    this.mediaGeneration = 0,
    this.pausedForPeer = false,
    this.playbackRevision = 0,
    this.rate = 1.0,
    this.quality = 'Auto',
    this.captionsOn = false,
    this.loopEnabled = false,
    this.volume = 1.0,
    this.joined = false,
    this.emptySince,
    List<Participant>? participants,
    List<ChatMessage>? messages,
  }) : positionMs = positionMs ?? positionSec * 1000,
       participants = participants ?? [],
       messages = messages ?? [];

  /// How long a room with nobody inside stays listed on the server before it
  /// is torn down. Matches the "15 minutes max" rule.
  static const Duration gracePeriod = Duration(minutes: 15);

  final String id;
  final String code;
  String name;
  String hostId;
  String sharing = 'stopped';
  int unread = 0;
  VideoItem video;

  bool isPublic;
  bool locked;
  bool allowVoice;
  bool preserveHistory;

  // ---- playback -----------------------------------------------------------
  bool playing;
  int positionMs;
  int get positionSec => positionMs ~/ 1000;
  set positionSec(int value) => positionMs = value * 1000;
  int mediaGeneration;
  bool pausedForPeer;
  bool scheduled = false;
  bool get shouldPlay => playing && !scheduled;
  bool get wantsPlay => playing || pausedForPeer;
  double correction = 1;
  double get effectiveRate => rate * correction;
  int playbackRevision;
  double rate;
  String quality;
  List<String> availableQualities = const [];
  bool captionsOn;
  bool loopEnabled;
  double volume;

  // ---- presence / lifecycle ----------------------------------------------
  /// True once *this* client has joined/hosted the room. Joined rooms keep
  /// showing on the server while dormant, until the grace period expires.
  bool joined;

  /// When the last person left. `null` while the room is occupied. Used to
  /// show the "closing in" countdown and to reap the room after 15 minutes.
  DateTime? emptySince;

  final List<Participant> participants;
  final List<ChatMessage> messages;
  final List<VideoItem> queue = [];

  Participant? get host {
    for (final p in participants) {
      if (p.isHost) return p;
    }
    return null;
  }

  /// A room with nobody present, waiting out its grace period.
  bool get isDormant => emptySince != null;

  /// Time left before the room is destroyed. Zero once it is due.
  Duration get timeToClose {
    final since = emptySince;
    if (since == null) return Duration.zero;
    final remaining = gracePeriod - DateTime.now().difference(since);
    return remaining.isNegative ? Duration.zero : remaining;
  }

  /// 0..1 progress through the grace period (1 = just emptied, 0 = due).
  double get closingFraction {
    final since = emptySince;
    if (since == null) return 1;
    final elapsed = DateTime.now().difference(since).inMilliseconds;
    final total = gracePeriod.inMilliseconds;
    return (1 - elapsed / total).clamp(0.0, 1.0);
  }
}

/// Playback speed presets offered in the player settings menu.
const List<double> kPlaybackSpeeds = <double>[
  0.5,
  0.75,
  1.0,
  1.25,
  1.5,
  1.75,
  2.0,
];

/// Video quality ceilings offered in the player settings menu.
const List<String> kVideoQualities = <String>[
  'Auto',
  '2160p',
  '1440p',
  '1080p',
  '720p',
  '480p',
  '360p',
  '240p',
];

/// Lightweight playback view-model rendered by the player; real sync lives in
/// the Rust backend (not implemented here).
class PlaybackState {
  const PlaybackState({
    required this.position,
    required this.playing,
    this.rate = 1.0,
    this.buffering,
  });

  final int position;
  final bool playing;
  final double rate;
  final double? buffering;
}

List<Color> avatarGradient(String seed) {
  const pairs = <List<Color>>[
    [Color(0xFFFFB25B), Color(0xFFFF6A3D)],
    [Color(0xFF58E0B0), Color(0xFF2AA5C9)],
    [Color(0xFF7FB4FF), Color(0xFF6C63FF)],
    [Color(0xFFFF8FA3), Color(0xFFD64577)],
    [Color(0xFFF7CE6B), Color(0xFFE08A2B)],
    [Color(0xFF9BE38C), Color(0xFF3BB37E)],
    [Color(0xFFB79CFF), Color(0xFF7B5BE0)],
    [Color(0xFF6FE3D6), Color(0xFF2E9BB5)],
  ];
  final i = seed.codeUnits.fold<int>(0, (a, b) => a + b) % pairs.length;
  return pairs[i];
}

String initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  if (parts.isEmpty || parts.first.isEmpty) return '?';
  if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
  return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
      .toUpperCase();
}
