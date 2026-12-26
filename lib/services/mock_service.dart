import '../models/models.dart';
import '../utils/utils.dart';

/// MOCK SERVICE — the single boundary between the UI and the future Rust
/// backend. Every method is in-memory and returns realistic data with a small
/// latency so loading states are exercised. Replace with a RustService that
/// calls the real endpoints (same signatures). No real network I/O here.
class MockService {
  final String youId = 'you';

  VideoItem _video(String id, String title, String channel, int secs, int viewers, {bool live = false}) =>
      VideoItem(id: id, title: title, channel: channel, durationSec: secs, posterSeed: id, viewers: viewers, isLive: live);

  List<VideoItem> trending() => [
        _video('br2049', 'Blade Runner 2049', 'Warner Bros.', 9840, 1280, live: true),
        _video('dune2', 'Dune: Part Two', 'Legendary', 9960, 942),
        _video('arrival', 'Arrival', 'Paramount', 6960, 613),
        _video('interstellar', 'Interstellar', 'Paramount', 10140, 2201),
        _video('spirited', 'Spirited Away', 'Studio Ghibli', 7500, 871),
        _video('tenet', 'Tenet', 'Warner Bros.', 9000, 402),
        _video('oppenheimer', 'Oppenheimer', 'Universal', 10800, 1560),
        _video('whiplash', 'Whiplash', 'Sony', 6420, 355),
      ];

  Room _makeRoom(String id, String code, String name, String hostId, VideoItem v,
          {bool isPublic = true, int basePlayers = 4, int pos = 0, bool playing = true}) =>
      Room(
        id: id,
        code: code,
        name: name,
        hostId: hostId,
        video: v,
        isPublic: isPublic,
        playing: playing,
        positionSec: pos,
        participants: _participantsFor(hostId, isPublic ? basePlayers : 2),
        messages: _messagesFor(),
      );

  List<Participant> _participantsFor(String hostId, int count) {
    final roster = <List<String>>[
      ['Aarav', 'aarav'],
      ['Meera', 'meera'],
      ['Sam', 'sam'],
      ['Chris', 'chris'],
      ['Priya', 'priya'],
      ['Diego', 'diego'],
      ['Yuki', 'yuki'],
      ['Noor', 'noor'],
    ];
    final out = <Participant>[];
    for (var i = 0; i < count && i < roster.length; i++) {
      final name = roster[i][0];
      final id = roster[i][1];
      out.add(Participant(
        id: id,
        name: name,
        avatarSeed: id,
        role: id == hostId ? Role.host : Role.member,
        isYou: false,
        voiceState: i == 0 ? VoiceState.live : (i == 2 ? VoiceState.muted : VoiceState.live),
        speaking: false,
        sync: i == 3 ? SyncState.buffering : SyncState.inSync,
      ));
    }
    return out;
  }

  List<ChatMessage> _messagesFor() {
    final now = DateTime.now();
    ChatMessage m(String id, String name, String seed, String text, int agoSec, {bool own = false, bool sys = false}) =>
        ChatMessage(
          id: id,
          authorId: name.toLowerCase(),
          authorName: name,
          avatarSeed: seed,
          text: text,
          time: now.subtract(Duration(seconds: agoSec)),
          isOwn: own,
          isSystem: sys,
        );
    return [
      m('m1', 'Aarav', 'aarav', 'everyone ready? 🔥', 260),
      m('m2', 'Meera', 'meera', 'ready!!', 240),
      m('m3', 'System', '', 'Sam joined the room', 200, sys: true),
      m('m4', 'Chris', 'chris', 'this opening shot is unreal', 150),
      m('m5', 'Priya', 'priya', 'wait for me i’m grabbing snacks', 90, own: true),
      m('m6', 'Aarav', 'aarav', 'no spoilers in chat pls 🙏', 40),
    ];
  }

  Room featuredRoom() => _makeRoom(
        'br2049room',
        '9F2KQM',
        'Friday Noir',
        'aarav',
        _video('br2049', 'Blade Runner 2049', 'Warner Bros.', 9840, 5, live: true),
        basePlayers: 5,
        pos: 724,
        playing: true,
      );

  Future<List<Room>> fetchRooms() async {
    await Future<void>.delayed(const Duration(milliseconds: 420));
    return [
      featuredRoom(),
      _makeRoom('dune2room', 'K3M8RQ', 'Dune night', 'meera', _video('dune2', 'Dune: Part Two', 'Legendary', 9960, 12), basePlayers: 4, pos: 120, playing: true),
      _makeRoom('arrivalroom', 'P7WQ2N', 'quiet sci-fi', 'sam', _video('arrival', 'Arrival', 'Paramount', 6960, 8), basePlayers: 3, pos: 3000, playing: false),
      _makeRoom('ghibliroom', 'H5RT9X', 'Ghibli sunday', 'yuki', _video('spirited', 'Spirited Away', 'Studio Ghibli', 7500, 21), basePlayers: 6, pos: 900, playing: true),
    ];
  }

  Future<List<Room>> fetchPublicRooms() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    return [
      _makeRoom('interroom', 'Q2LK7M', 'Interstellar IMAX', 'diego', _video('interstellar', 'Interstellar', 'Paramount', 10140, 34), basePlayers: 6, pos: 2400),
      _makeRoom('oppenroom', 'Z8NM3P', 'Oppenheimer watch', 'noor', _video('oppenheimer', 'Oppenheimer', 'Universal', 10800, 18), basePlayers: 5, pos: 600),
      _makeRoom('tenetroom', 'B4VC6X', 'tenet (confused)', 'chris', _video('tenet', 'Tenet', 'Warner Bros.', 9000, 9), basePlayers: 3, pos: 4500),
      _makeRoom('whiplashroom', 'M9KD2V', 'whiplash — stress night', 'sam', _video('whiplash', 'Whiplash', 'Sony', 6420, 7), basePlayers: 2, pos: 1200),
    ];
  }

  /// A small searchable catalog used by the in-room "search & play" sheet and
  /// the discovery grid. Matches on title or channel.
  List<VideoItem> catalog() => [
        ...trending(),
        _video('pastlives', 'Past Lives', 'A24', 6420, 388),
        _video('eeaaos', 'Everything Everywhere All at Once', 'A24', 8040, 512),
        _video('parasite', 'Parasite', 'CJ ENM', 7920, 940),
        _video('spiderverse', 'Across the Spider-Verse', 'Sony', 8460, 1730, live: true),
        _video('godfather', 'The Godfather', 'Paramount', 10500, 720),
        _video('pulpfiction', 'Pulp Fiction', 'Miramax', 9240, 600),
        _video('lalaland', 'La La Land', 'Lionsgate', 7740, 480),
        _video('lighthouse', 'The Lighthouse', 'A24', 6540, 210),
      ];

  Future<List<VideoItem>> searchVideos(String query) async {
    await Future<void>.delayed(const Duration(milliseconds: 320));
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return catalog().take(6).toList();
    return catalog()
        .where((v) => v.title.toLowerCase().contains(q) || v.channel.toLowerCase().contains(q))
        .toList();
  }

  Future<VideoItem?> parseVideo(String url) async {
    await Future<void>.delayed(const Duration(milliseconds: 650));
    final id = youtubeVideoId(url);
    if (id == null) return null;
    return VideoItem(
      id: id,
      title: 'Pasted YouTube video',
      channel: 'youtube.com',
      durationSec: 4920,
      posterSeed: id,
      viewers: 0,
    );
  }

  Future<Room> createRoom({
    required VideoItem video,
    required String name,
    required bool isPublic,
    required bool locked,
    required bool allowVoice,
    required AppUser host,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 700));
    return Room(
      id: 'room-${DateTime.now().millisecondsSinceEpoch}',
      code: generateRoomCode(),
      name: name.isEmpty ? video.title : name,
      hostId: host.id,
      video: video,
      isPublic: isPublic,
      locked: locked,
      allowVoice: allowVoice,
      playing: false,
      participants: [
        Participant(id: host.id, name: host.name, avatarSeed: host.avatarSeed, role: Role.host, isYou: true, voiceState: VoiceState.muted),
      ],
      messages: [
        ChatMessage(
          id: 'sys1',
          authorId: 'system',
          authorName: 'System',
          avatarSeed: '',
          text: 'Room created. Share the link to invite friends.',
          time: DateTime.now(),
          isSystem: true,
        ),
      ],
    );
  }

  Future<Room?> resolveRoomCode(String code) async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final normalized = code.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    if (normalized == '9F2KQM') return featuredRoom();
    if (normalized.length >= 4) {
      return _makeRoom('resolved-$normalized', normalized, 'Shared watch party', 'meera',
          _video('dune2', 'Dune: Part Two', 'Legendary', 9960, 6), basePlayers: 4, pos: 1500);
    }
    return null;
  }
}
