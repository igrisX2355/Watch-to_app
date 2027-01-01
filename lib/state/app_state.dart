import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../models/models.dart' hide PlaybackState;
import '../models/reaction_catalog.dart';
import '../services/framework_client.dart';
import '../services/party_media.dart';
import '../services/room_clock.dart';
import '../services/mock_service.dart';
import '../services/stream_resolver.dart';
import '../services/yt_service.dart';
import '../services/video_feed.dart';
import '../utils/utils.dart';
import '../soul_night/appearance.dart';

typedef Expression = ({Room room, String actor, String emoji});

class _ReactionIntent {
  _ReactionIntent(this.confirmed) : desired = confirmed;
  bool confirmed, desired;
  Future<void>? sending;
}

class AppState extends ChangeNotifier {
  AppState({MockService? service, YtService? youtube, FrameworkClient? client})
    : _service = service ?? MockService(),
      _client = client ?? FrameworkClient(),
      _youtube = youtube;

  final MockService _service;
  final FrameworkClient _client;
  final _voiceMeters = ValueNotifier<int>(0);
  Listenable get voiceMeters => _voiceMeters;
  Object? _lastMediaControls;
  Object get _mediaControls => (
    media.voiceJoined, media.connected, media.status, media.error,
    media.mic, media.speaker, media.volume, media.input, media.output,
    media.routes, media.route, canShareScreen, media.screenSession,
    media.publishing, media.viewing, media.screenStarting, media.screenPaused,
    media.screenError,
  );

  late final PartyMedia media = PartyMedia(_client, () {
    if (_disposed || _activeRoom == null || media.room == null) return;
    for (final person in _activeRoom!.participants) {
      person.level = media.levels[person.id] ?? 0;
    }
    final controls = _mediaControls;
    final metersOnly = controls == _lastMediaControls;
    _lastMediaControls = controls;
    if (appearance.living && metersOnly) {
      _voiceMeters.value++;
      return;
    }
    notifyListeners();
  });
  GuestIdentity? _identity;
  String? identityError;
  bool get backendReady => _client.configured;
  GuestIdentity? get identity => _identity;
  final resolver = nativePlayback ? StreamResolver() : null;
  static const accelerationModes = {'auto': 'Automatic', 'hardware': 'Hardware preferred', 'software': 'Compatibility'};
  String acceleration = 'auto';
  Map<String, String> desktopStats = const {};
  final List<String> playbackHistory = [];

  void desktopPhase(String phase) {
    if (playbackHistory.isNotEmpty && playbackHistory.last == phase) return;
    if (playbackHistory.length == 24) playbackHistory.removeAt(0);
    playbackHistory.add(phase);
    _progress.value++;
  }

  void setAcceleration(String mode) {
    if (!isWindowsDesktop || !accelerationModes.containsKey(mode) || mode == acceleration) return;
    acceleration = mode;
    final room = _activeRoom;
    if (room != null) {
      if (!remote && playbackError != null) room.playing = _resumeOnRetry;
      _beginSource();
    }
    notifyListeners();
    unawaited(SharedPreferences.getInstance().then((prefs) => prefs.setString('windowsAcceleration', mode)));
  }
  int sourceRevision = 0;
  int seekRevision = 0;
  String? playbackError;
  String? _youtubeHandoffId;
  String? get youtubeHandoffId => _activeRoom?.video.id == _youtubeHandoffId
      ? _youtubeHandoffId
      : null;
  bool _resumeOnRetry = false;
  bool _autoOffered = false;
  bool _showAuto = false;
  bool get showAuto => _showAuto;
  final _progress = ValueNotifier<int>(0);
  Listenable get playbackProgress => _progress;
  ({int width, int height, int dropped, int rendered, double fps, String? codec})? videoStats;
  int bufferedUntilSec = 0;
  bool _buffering = false;
  double? _bufferingProgress;

  bool get buffering => _buffering && _activeRoom?.playing == true;
  double? get bufferingProgress => buffering ? _bufferingProgress : null;

  void _resetBuffer() {
    bufferedUntilSec = 0;
    _buffering = false;
    _bufferingProgress = null;
  }

  void _beginSource() {
    _autoOffered = false;
    _showAuto = false;
    _resumeOnRetry = false;
    _positionSample = null;
    _activeRoom?.correction = 1;
    sourceRevision++;
    desktopStats = const {};
    playbackHistory.clear();
    videoStats = null;
    playbackError = null;
    _youtubeHandoffId = null;
    _resetBuffer();
    _buffering = resolver != null && _activeRoom?.video.id.isNotEmpty == true;
  }

  void reportBuffer(
    Room room, {
    required int revision,
    required Duration buffered,
    required bool buffering,
    required double percentage,
  }) {
    if (room != _activeRoom ||
        revision != sourceRevision ||
        playbackError != null)
      return;
    final end = buffered.inSeconds.clamp(0, room.video.durationSec);
    final progress =
        buffering && percentage.isFinite && percentage > 0 && percentage < 100
        ? percentage.round() / 100
        : null;
    final bufferingChanged = buffering != _buffering;
    final statusChanged =
        buffering != _buffering || progress != _bufferingProgress;
    if (end == bufferedUntilSec && !statusChanged) return;
    bufferedUntilSec = end;
    _buffering = buffering;
    _bufferingProgress = progress;
    if (statusChanged && (!isWindowsDesktop || bufferingChanged)) {
      notifyListeners();
    } else {
      _progress.value++;
    }
  }

  int? _positionSample;

  void reportPosition(Room room, int milliseconds, {required bool advancing}) {
    if (room != _activeRoom || milliseconds < 0) return;
    final previous = room.positionSec;
    _positionSample = advancing ? _clock.now : null;
    room.positionMs = milliseconds;
    if (previous != room.positionSec) _progress.value++;
  }

  int _estimatedPosition(Room room) {
    final sample = _positionSample;
    if (sample == null || !room.shouldPlay || _buffering) return room.positionMs;
    final elapsed = (_clock.now - sample).clamp(0, 1200);
    return room.positionMs + (elapsed * room.effectiveRate).round();
  }

  void reportPlayback(
    Room room, {
    int? position,
    int? duration,
    bool? playing,
    String? error,
    StreamFailure? streamFailure,
  }) {
    if (room != _activeRoom) return;
    if (duration == null && playing == null && error == null) {
      if (position != null && position != room.positionSec) {
        room.positionSec = position;
        _progress.value++;
      }
      return;
    }
    if (duration != null && duration > 0 && duration != room.video.durationSec) {
      room.video = room.video.copyWith(durationSec: duration);
    }
    if (position != null) room.positionSec = position;
    if (playing != null) room.playing = playing;
    if (error != null) {
      videoStats = null;
      if (playbackError == null) _resumeOnRetry = room.playing;
      playbackError = error;
      _youtubeHandoffId =
          isWindowsDesktop &&
              streamFailure?.requiresYouTube == true &&
              room.video.fromYouTube &&
              RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(room.video.id)
              ? room.video.id
              : null;
      if (!remote) room.playing = false;
      if (_youtubeHandoffId != null) {
        _showAuto = false;
      } else if (room.video.fromYouTube &&
          !room.video.isLive && room.quality != 'Auto') {
        _showAuto = true;
      }
      _resetBuffer();
    }
    notifyListeners();
  }

  void completePlayback(
    Room room, {
    required Duration position,
    String? deliveryError,
  }) {
    if (room != _activeRoom || playbackError != null) return;
    final duration = room.video.durationSec;
    if (deliveryError != null ||
        (!room.video.isLive && position.inSeconds + 2 < duration)) {
      reportPlayback(room, error: deliveryError ?? 'The stream ended early');
    } else if (!room.loopEnabled) {
      if (isHost && room.queue.isNotEmpty) {
        playNext();
      } else {
        reportPlayback(room, playing: false, position: duration);
      }
    }
  }

  final YtService? _youtube;
  int _homeRequest = 0;
  bool demoCatalog = false;
  double _fractionalPosition = 0;

  final appearance = AppearanceController();
  final _expressions = StreamController<Expression>.broadcast(sync:true);
  Stream<Expression> get expressions => _expressions.stream;
  void _express(Room room, String actor, String emoji) {
    if (!_disposed && room == _activeRoom && _expressions.hasListener) {
      _expressions.add((room:room,actor:actor,emoji:emoji));
    }
  }
  ThemeMode get themeMode => appearance.brightness;

  AppUser? _user;
  AppUser? get user => _user;
  String defaultQuality = 'Auto';
  bool forceFullscreen = false;
  bool _solo = false;
  bool get solo => _solo;

  void restoreProfile(SharedPreferences preferences) {
    if (isWindowsDesktop) {
      final mode = preferences.getString('windowsAcceleration');
      if (mode != null && accelerationModes.containsKey(mode)) acceleration = mode;
      if (preferences.containsKey('windowsOfficialPlayer')) unawaited(preferences.remove('windowsOfficialPlayer'));
    }
    appearance.restore(preferences);
    forceFullscreen = preferences.getBool('forceFullscreen') ?? false;
    final quality = preferences.getString('defaultQuality');
    if (quality != null && kVideoQualities.contains(quality))
      defaultQuality = quality;
    final name = preferences.getString('displayName')?.trim();
    if (name != null && name.isNotEmpty) {
      if (resolver != null) {
        feed.restore(preferences);
        feed.start();
      }
      _user = AppUser(
        id: 'you',
        name: name,
        avatarSeed: preferences.getString('avatarSeed') ?? name,
      );
      _client.restoreToken(preferences.getString('guestSessionToken'));
      notifyListeners();
      unawaited(_ensureSession());
    }
  }

  Future<void> setForceFullscreen(bool enabled) async {
    if (forceFullscreen == enabled) return;
    forceFullscreen = enabled;
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('forceFullscreen', enabled);
  }

  Future<void> setDefaultQuality(String quality) async {
    if (!kVideoQualities.contains(quality)) return;
    defaultQuality = quality;
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('defaultQuality', quality);
  }

  bool _homeLoading = false;
  bool get homeLoading => _homeLoading;

  List<Room> _rooms = const [];
  List<Room> get rooms => _rooms;

  List<Room> _publicRooms = const [];
  List<Room> get publicRooms => _publicRooms;

  late final feed = videoFeed('');
  VideoFeed videoFeed(String query) => VideoFeed(query, (cursor) async {
    if (resolver != null) return resolver!.search(query, cursor);
    if (query.isNotEmpty) return (items: await searchVideos(query), next: null);
    List<VideoItem>? results;
    try {
      results = await _youtube?.trending();
    } on YtException {
      results = null;
    }
    demoCatalog = results == null;
    return (items: results ?? _service.trending(), next: null);
  });

  Room? _activeRoom;
  Room? get activeRoom => _activeRoom;

  ConnectionStatus _connection = ConnectionStatus.connected;
  ConnectionStatus get connection => _connection;

  bool chatOpen = true;
  bool peopleOpen = false;
  final floating = StreamController<String>.broadcast();
  Future<void> floatEmoji(String emoji) async {
    final room = _activeRoom;
    if (room == null) return;
    floating.add(emoji);
    if (remote) {
      try {
        await _client.react(room.id, emoji: emoji);
      } catch (_) {
        _system(room, 'Reaction not delivered');
      }
    }
  }

  Timer? _ticker;
  StreamSubscription<Map<String, dynamic>>? _events;

  bool get isHost =>
      _activeRoom != null && _user != null && _activeRoom!.hostId == _user!.id;

  Participant? get self {
    final room = _activeRoom;
    if (room == null) return null;
    for (final p in room.participants) {
      if (p.isYou) return p;
    }
    return null;
  }

  // ---- session -------------------------------------------------------------
  bool _disposed = false;
  Future<bool>? _session;
  Timer? _socialTimer;
  int notifications = 0;
  FrameworkClient get api => _client;
  bool get remote => _client.configured && !_solo;
  bool get canShareScreen => remote && isHost && media.room == _activeRoom?.id &&
      _activeRoom?.sharing == 'stopped' && !media.publishing;
  bool get canManage => isHost || self?.role == Role.leader;

  void setDisplayName(String value, {String? avatar}) {
    final name = value.trim();
    if (name.isEmpty) return;
    _user = AppUser(
      id: _identity?.id ?? 'you',
      name: name,
      avatarSeed: avatar ?? name,
    );
    notifyListeners();
    unawaited(_ensureSession());
  }

  Future<void> editProfile(String name, String avatar) async {
    if (name.trim().isEmpty) return;
    if (backendReady) {
      if (!await _ensureSession()) throw StateError('Service unavailable');
      _identity = await _client.updateProfile(
        displayName: name.trim(),
        avatar: avatar,
      );
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('displayName', name.trim());
    await prefs.setString('avatarSeed', avatar);
    setDisplayName(name, avatar: avatar);
  }

  Future<bool> _ensureSession() {
    if (!backendReady || _user == null) return Future.value(false);
    if (_identity != null) return Future.value(true);
    return _session ??= _connectGuest().whenComplete(() => _session = null);
  }

  Future<bool> _connectGuest() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      GuestIdentity? guest;
      if (_client.hasSession) {
        try {
          guest = await _client.currentGuest();
        } on ApiException catch (error) {
          if (error.status != 401) rethrow;
          _client.restoreToken(null);
          await preferences.remove('guestSessionToken');
        }
      }
      guest ??= await _client.createGuest(
        displayName: _user!.name,
        avatar: _user!.avatarSeed,
      );
      await preferences.setString('guestSessionToken', _client.token!);
      if (_disposed) return false;
      _identity = guest;
      _client.userId = guest.id;
      _user = AppUser(
        id: guest.id,
        name: guest.displayName,
        avatarSeed: guest.avatar,
      );
      identityError = null;
      _socialTimer?.cancel();
      _socialTimer = Timer.periodic(
        const Duration(seconds: 20),
        (_) => refreshNotifications(),
      );
      unawaited(refreshNotifications());
      notifyListeners();
      return true;
    } catch (error) {
      identityError = error.toString();
      if (!_disposed) notifyListeners();
      return false;
    }
  }

  Future<void> refreshNotifications() async {
    if (!await _ensureSession() || _away) return;
    try {
      final feed = await _client.notifications();
      final count =
          (feed['room_invites'] as List).length +
          (feed['friend_requests'] as List).length;
      if (!_disposed && notifications != count) {
        notifications = count;
        notifyListeners();
      }
    } catch (_) {}
  }

  void setThemeMode(ThemeMode mode) {
    appearance.update(brightness: mode);
    notifyListeners();
  }

  // ---- home ---------------------------------------------------------------
  Future<void> loadHome() async {
    final request = ++_homeRequest;
    _homeLoading = true;
    notifyListeners();
    feed.start();
    if (resolver != null || _client.configured) {
      // Rooms are server-backed; without the deployed server we surface no
      // stale/mock rooms on device. Real rooms appear once you create one.
      _homeLoading = false;
      notifyListeners();
      return;
    }
    final results = await Future.wait([
      _service.fetchRooms(),
      _service.fetchPublicRooms(),
    ]);
    if (request != _homeRequest) return;
    _rooms = results[0];
    _publicRooms = results[1];
    _homeLoading = false;
    notifyListeners();
  }

  // ---- rooms --------------------------------------------------------------
  Future<VideoItem?> parseVideo(String url) async {
    if (resolver != null) return resolver!.parse(url);
    if (_youtube == null) return _service.parseVideo(url);
    final id = youtubeVideoId(url);
    if (id == null) return null;
    try {
      final video = await _youtube.video(id);
      if (video.durationSec <= 0) {
        return VideoItem(
          id: video.id,
          title: video.title,
          channel: video.channel,
          durationSec: 600,
          posterSeed: video.posterSeed,
          viewers: video.viewers,
          isLive: video.isLive,
          thumbnail: video.thumbnail,
          fromYouTube: video.fromYouTube,
        );
      }
      return video;
    } on YtException {
      return _service.parseVideo(url);
    }
  }

  Future<Room> createRoom({
    required VideoItem video,
    required String name,
    required bool isPublic,
    required bool locked,
    required bool allowVoice,
  }) async {
    if (_client.configured) {
      if (!await _ensureSession())
        throw StateError(identityError ?? 'Backend unavailable');
      final server = await _client.createRoom(
        name: name.isEmpty ? video.title : name,
      );
      final room = Room(
        id: server.id,
        code: server.invite,
        name: server.name,
        hostId: server.hostId,
        video: video,
        isPublic: isPublic,
        locked: locked,
        allowVoice: allowVoice,
      );
      room.participants.add(
        Participant(
          id: server.hostId,
          name: _user!.name,
          avatarSeed: _user!.avatarSeed,
          role: Role.host,
          isYou: true,
        ),
      );
      if (video.id.isNotEmpty) {
        final initial = await _client.commandPlayback(
          server.id,
          videoId: video.id,
          positionMs: 0,
          playing: false,
          expectedRevision: 0,
        );
        room.playbackRevision = initial.revision;
        room.mediaGeneration = initial.mediaGeneration;
      }
      if (!allowVoice)
        await _client.moderate(room.id, room.hostId, 'end_voice');
      _rooms = [room, ..._rooms];
      notifyListeners();
      return room;
    }
    final room = await _service.createRoom(
      video: video,
      name: name,
      isPublic: isPublic,
      locked: locked,
      allowVoice: allowVoice,
      host: _user!,
    );
    _rooms = [room, ..._rooms];
    notifyListeners();
    return room;
  }

  Future<Room?> resolveCode(String code) async {
    if (_client.configured) {
      final invite = parseRoomInvite(code);
      if (invite == null) return null;
      if (!await _ensureSession()) throw StateError('Service unavailable');
      try {
        final preview = await _client.previewInvite(invite);
        return Room(
          id: preview['room_id'],
          code: invite,
          name: preview['name'],
          hostId: preview['host_id'],
          video: VideoItem(
            id: '',
            title: preview['name'],
            channel: 'Watchto',
            durationSec: 0,
            posterSeed: invite,
          ),
        );
      } on ApiException catch (error) {
        if (error.status == 404 || error.status == 410) return null;
        rethrow;
      }
    }
    for (final room in _rooms) {
      if (room.code == code.trim().toUpperCase()) return room;
    }
    if (resolver == null) return _service.resolveRoomCode(code);
    return null;
  }

  void watchAlone(VideoItem video) {
    final host = _user!;
    openRoom(
      Room(
        id: 'solo-${DateTime.now().microsecondsSinceEpoch}',
        code: generateRoomCode(),
        name: video.title,
        hostId: host.id,
        video: video,
        playing: true,
        allowVoice: false,
      ),
      solo: true,
    );
  }

  bool _creatingParty = false;

  Future<void> startWatchParty() async {
    final room = _activeRoom;
    final host = _user;
    if (!_solo || room == null || host == null || _creatingParty) return;
    if (backendReady) {
      _creatingParty = true;
      final revision = sourceRevision;
      try {
        final party = await createRoom(
          video: room.video,
          name: room.name,
          isPublic: false,
          locked: false,
          allowVoice: true,
        );
        if (_disposed || room != _activeRoom || revision != sourceRevision) {
          _rooms = _rooms.where((item) => item != party).toList();
          await _client.closeRoom(party.id);
          return;
        }
        party.video = room.video;
        party.quality = room.quality;
        party.availableQualities = room.availableQualities;
        party.volume = room.volume;
        party.rate = room.rate;
        party.captionsOn = room.captionsOn;
        party.loopEnabled = room.loopEnabled;
        party.positionMs = room.positionMs;
        party.playing = room.playing;
        party.queue.addAll(room.queue);
        openRoom(party, preservePlayback: true);
        await _pushPlayback(party);
      } catch (error) {
        identityError = error.toString();
        if (!_disposed) notifyListeners();
      } finally {
        _creatingParty = false;
      }
      return;
    }
    _solo = false;
    room.joined = true;
    room.allowVoice = true;
    room.participants.add(
      Participant(
        id: host.id,
        name: host.name,
        avatarSeed: host.avatarSeed,
        role: Role.host,
        isYou: true,
      ),
    );
    _ensureListed(room);
    notifyListeners();
  }

  void openRoom(
    Room room, {
    bool replace = true,
    bool solo = false,
    bool preservePlayback = false,
  }) {
    _reactionNotice?.cancel();
    reactionFailed = false;
    _solo = solo;
    if (!preservePlayback) {
      room.availableQualities = const [];
      room.quality = defaultQuality;
    }
    room.joined = !solo;
    room.emptySince = null;
    if (!solo) {
      final profile = _user;
      if (profile != null && !room.participants.any((person) => person.isYou)) {
        room.participants.add(
          Participant(
            id: profile.id,
            name: profile.name,
            avatarSeed: profile.avatarSeed,
            role: room.hostId == profile.id ? Role.host : Role.member,
            isYou: true,
          ),
        );
      }
      _ensureListed(room);
    }
    _activeRoom = room;
    _connection = ConnectionStatus.connected;
    if (!preservePlayback) _beginSource();
    _disconnect();
    if (remote) {
      _connection = ConnectionStatus.connecting;
      if (_identity != null) {
        media.attach(room.id);
        media.reconcileScreen(host:isHost,status:room.sharing);
      }
      _listen(room);
      if (_identity == null) unawaited(_loadChat(room));
      _heartbeat = Timer.periodic(
        const Duration(seconds: 2),
        (_) => _sync(room),
      );
    }
    if (resolver == null) _startTicker();
    _stopReaperIfIdle();
    _lastMediaControls = _mediaControls;
    notifyListeners();
  }

  Future<Room> confirmJoin(Room preview) async {
    if (!backendReady) return preview;
    if (!await _ensureSession()) throw StateError('Service unavailable');
    return admitted(await _client.joinRoom(preview.id));
  }

  Future<Room> admitted(ServerRoom server) async {
    final playback = await _client.playback(server.id);
    return Room(
      id: server.id,
      name: server.name,
      code: server.invite,
      hostId: server.hostId,
      preserveHistory: server.preserveHistory,
      video: VideoItem(
        id: playback.videoId ?? '',
        title: server.name,
        channel: 'Watchto',
        durationSec: 0,
        posterSeed: playback.videoId ?? server.id,
        fromYouTube: playback.videoId?.isNotEmpty == true,
      ),
      positionMs: playback.positionMs,
      rate: playback.rate,
      mediaGeneration: playback.mediaGeneration,
      pausedForPeer: playback.pausedForPeer,
      playing: playback.playing,
      playbackRevision: playback.revision,
    )..sharing=server.sharing
     ..scheduled=playback.playing && playback.executeAtMs > playback.serverTimeMs;
  }

  Timer? _heartbeat, _retry;
  int _attempts = 0, _generation = 0, _rosterRequest = 0;
  final _clock = RoomClock();
  bool _reporting = false;
  int _lastSnapshotTime = 0;
  int? _pendingProbe;
  Timer? _scheduledStart;
  bool _away = false, _syncing = false;
  void lifecycle(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        !backendReady ||
        _identity == null)
      return;
    _away = state != AppLifecycleState.resumed;
    unawaited(
      (_away ? _client.background() : _client.foreground()).catchError((_) {}),
    );
    final room = _activeRoom;
    if (room != null && remote) {
      if (_away) {
        _pendingProbe = null;
        _clock.reset();
        _positionSample = null;
        unawaited(_client.reportHealth(room.id, 'away', room.mediaGeneration).catchError((_) {}));
      } else {
        unawaited(_sync(room));
        _refreshRoster(room);
      }
    }
  }

  void _disconnect() {
    _commandSession++;
    _commands = Future.value();
    _sending = 0;
    _scheduledStart?.cancel();
    _client.clearRoomStream();
    _pendingProbe = null;
    _pendingReactions.clear();
    _recentReactions.clear();
    media.detach();
    _generation++;
    _rosterRequest++;
    _retry?.cancel();
    _heartbeat?.cancel();
    _events?.cancel();
    _events = null;
    _attempts = 0;
    _clock.reset();
    _lastSnapshotTime = 0;
    _reporting = false;
    _syncing = false;
  }

  void _listen(Room room) {
    final generation = ++_generation;
    _pendingProbe = null;
    _syncing = false;
    _reporting = false;
    void retry() {
      if (generation != _generation || _activeRoom != room || _disposed) return;
      _connection = ConnectionStatus.reconnecting;
      _retry?.cancel();
      _retry = Timer(
        Duration(seconds: 1 << (_attempts++).clamp(0, 4)),
        () async {
          try {
            await _client.joinRoom(room.id);
            if (_activeRoom == room && generation == _generation) _listen(room);
          } on ApiException catch (error) {
            if (generation != _generation) return;
            if ([401, 403, 404].contains(error.status)) {
              _disconnect();
              _activeRoom = null;
              _ticker?.cancel();
              _rooms = _rooms.where((item) => item.id != room.id).toList();
              notifyListeners();
            } else {
              retry();
            }
          } catch (_) {
            retry();
          }
        },
      );
      notifyListeners();
    }

    _events = _client
        .watchRoom(room.id)
        .listen(
          (event) {
            if (generation == _generation) _onRoomEvent(room, event);
          },
          onError: (_) => retry(),
          onDone: retry,
          cancelOnError: true,
        );
  }

  Future<void> _sync(Room room) async {
    if (room != _activeRoom || _syncing ||
        _away ||
        _identity == null ||
        _connection != ConnectionStatus.connected)
      return;
    final generation = _generation;
    _syncing = true;
    if (!_reporting) {
      _reporting = true;
      final health = playbackError != null ? 'away' : (_buffering ? 'buffering' : 'ready');
      unawaited(_client.reportHealth(room.id, health, room.mediaGeneration).catchError((_) {}).whenComplete(() {
        if (generation == _generation) _reporting = false;
      }));
    }
    try {
      final start = _clock.now;
      if (_pendingProbe == null && _client.probe(room.id,start)) {
        _pendingProbe = start;
        return;
      }
      _pendingProbe = null;
      final snapshot = await _client.playback(room.id);
      if (generation != _generation || _activeRoom != room || _away) return;
      _clock.sample(start, _clock.now, snapshot.serverTimeMs);
      _applyPlayback(room, snapshot);
    } catch (_) {
      return;
    } finally {
      if (generation == _generation) _syncing = false;
    }
  }

  void _applyPlayback(Room room, PlaybackState snapshot) {
    if (snapshot.revision < room.playbackRevision || _away) return;
    final revised = snapshot.revision != room.playbackRevision;
    if (!revised && snapshot.serverTimeMs < _lastSnapshotTime) return;
    _lastSnapshotTime = snapshot.serverTimeMs;
    room.playbackRevision = snapshot.revision;
    if (isHost && _sending > 0) return;
    final video = snapshot.videoId;
    if (video == null) return;
    final changed = room.video.id != video;
    if (changed) {
      room.video = VideoItem(
        id: video,
        title: room.name,
        channel: 'Watchto',
        durationSec: 0,
        posterSeed: video,
        fromYouTube: true,
      );
      room.availableQualities = const [];
      _beginSource();
    }
    final now = _clock.serverNow ?? snapshot.serverTimeMs;
    final anchor = snapshot.executeAtMs > snapshot.serverTimeMs
        ? snapshot.executeAtMs : snapshot.serverTimeMs;
    final elapsed = snapshot.playing ? (now - anchor).clamp(0, 10000) : 0;
    final delay = snapshot.playing && snapshot.executeAtMs > snapshot.serverTimeMs
        ? (anchor - now).clamp(0, 300) : 0;
    final wasScheduled = room.scheduled;
    _scheduledStart?.cancel();
    room.scheduled = delay > 0;
    if (room.scheduled) {
      _scheduledStart = Timer(Duration(milliseconds:delay), () {
        if (_activeRoom != room || _disposed || !room.scheduled) return;
        room.scheduled = false;
        _positionSample = null;
        notifyListeners();
      });
    }
    final target = snapshot.positionMs + (elapsed * snapshot.rate).round();
    final delta = target - _estimatedPosition(room);
    final adjust = driftCorrection(delta, playing: snapshot.playing);
    final seek = !room.video.isLive && (changed ||
        (revised && delta.abs() > 250) || (!_buffering && adjust.seek));
    final factor = seek || room.video.isLive || _buffering ? 1.0 : adjust.factor;
    final controlsChanged = wasScheduled != room.scheduled || room.rate != snapshot.rate || room.correction != factor ||
        room.playing != snapshot.playing || room.pausedForPeer != snapshot.pausedForPeer;
    room.mediaGeneration = snapshot.mediaGeneration;
    room.rate = snapshot.rate;
    room.correction = factor;
    room.pausedForPeer = snapshot.pausedForPeer;
    if (seek) {
      room.positionMs = target;
      _positionSample = null;
      seekRevision++;
    }
    if (seek || changed || controlsChanged) {
      room.playing = snapshot.playing;
      notifyListeners();
    }
  }

  void _trim(Room room) {
    if (!room.preserveHistory && room.messages.length > 130)
      room.messages.removeRange(0, room.messages.length - 130);
  }

  void _system(Room room, String text) {
    if (_activeRoom != room) return;
    room.messages.add(
      ChatMessage(
        id: 'notice-${_client.newMessageId()}',
        authorId: '',
        authorName: 'Watchto',
        avatarSeed: 'orbit',
        text: text,
        time: DateTime.now(),
        isSystem: true,
      ),
    );
    _trim(room);
    notifyListeners();
  }

  Future<void> _roster(Room room, {bool announce = false}) async {
    final request = ++_rosterRequest;
    final snapshot = await _client.roster(room.id);
    if (request != _rosterRequest || _activeRoom != room) return;
    _applyRoster(room,snapshot,announce:announce);
  }

  void _applyRoster(Room room, Map<String,dynamic> snapshot, {bool announce=false}) {
    final old = {
      for (final member in room.participants) member.id: member.name,
    };
    final sharing = room.sharing;
    final host = room.hostId;
    room.hostId = snapshot['host_id'];
    room.allowVoice = snapshot['allow_voice'];
    final preserve = snapshot['preserve_history'] as bool? ?? true;
    if (room.preserveHistory != preserve) room.messages.clear();
    room.preserveHistory = preserve;
    room.sharing = snapshot['sharing']['status'];
    room.participants.clear();
    for (final data in snapshot['members'] as List) {
      final person =
          Participant(
              id: data['id'],
              name: data['display_name'],
              avatarSeed: data['avatar'],
              role: data['id'] == room.hostId
                  ? Role.host
                  : data['leader']
                  ? Role.leader
                  : Role.member,
              isYou: data['id'] == _identity?.id,
              voiceState: data['muted'] ? VoiceState.muted : VoiceState.live,
              speaking: data['speaking'],
            )
            ..blocked = data['blocked']
            ..online = data['online'];
      room.participants.add(person);
      if (old.remove(person.id) == null && announce)
        _system(room, '${person.name} joined');
    }
    if (!room.allowVoice) {
      media.stopVoice();
    } else if (self?.blocked == true && media.mic) {
      media.mute();
    }
    if (media.publishing && sharing!='stopped' && room.sharing=='stopped') {
      unawaited(media.stopVideo(signal: false));
    }
    media.reconcileScreen(host:isHost,status:room.sharing);
    if(sharing!=room.sharing && room.sharing=='stopped')unawaited(_sync(room));
    if (announce) {
      for (final name in old.values) {
        _system(room, '$name left');
      }
      if (sharing != room.sharing)
        _system(room, 'Screen sharing: ${room.sharing}');
      if (host != room.hostId) _system(room, '${room.host?.name} is now host');
    }
    notifyListeners();
  }

  void _refreshRoster(Room room, {bool announce = false}) => unawaited(
    _roster(room, announce: announce).catchError((_) {}),
  );

  void _onRoomEvent(Room room, Map<String, dynamic> event, {bool replay=false}) {
    if (_activeRoom != room) return;
    final data = event['data'];
    switch (event['type']) {
      case 'chat':
        final message = _chatFromServer(
          ServerChat.fromJson(data as Map<String, dynamic>),
          room.messages,
          showBarrage: !replay,
        );
        if (room.messages.any((item) => item.id == message.id)) return;
        room.messages.removeWhere((item) => item.id == 'pending-${message.id}');
        room.messages.add(message);
        if (!message.isOwn && !replay) room.unread++;
        _trim(room);
        if (replay) return;
        notifyListeners();
        _express(room,message.authorId,message.text);
        break;
      case 'connected':
        _attempts = 0;
        _connection = ConnectionStatus.connected;
        _rosterRequest++;
        _chatRequest++;
        _applyRoster(room,event['roster'] as Map<String,dynamic>);
        final history=event['chat'] as List?;
        if(history!=null){
          _restoreChat(room,history.cast<Map<String,dynamic>>().map(ServerChat.fromJson).toList());
        }else{
          for(final item in (event['replay'] as List).cast<Map<String,dynamic>>()){
            if(item['type']=='chat' || item['type']=='reaction')_onRoomEvent(room,item,replay:true);
          }
        }
        _applyPlayback(room, PlaybackState.fromJson(event['playback'] as Map<String,dynamic>));
        unawaited(_sync(room));
        notifyListeners();
        break;
      case 'probe':
        final sent=event['sent'] as int;
        if(sent!=_pendingProbe)return;
        _pendingProbe=null;
        if(_away)return;
        final sample=PlaybackState.fromJson(data as Map<String,dynamic>);
        _clock.sample(sent,_clock.now,sample.serverTimeMs);
        _applyPlayback(room,sample);
        break;
      case 'resync_required':
        _attempts = 0;
        _connection = ConnectionStatus.connected;
        unawaited(_loadChat(room));
        _refreshRoster(room);
        unawaited(_sync(room));
        notifyListeners();
        break;
      case 'participant_joined':
      case 'participant_left':
      case 'roster_changed':
      case 'sharing_changed':
        _refreshRoster(room, announce: true);
        break;
      case 'voice_state_changed':
        final person = room.participants
            .where((person) => person.id == data['identity_id'])
            .firstOrNull;
        if (person != null) {
          person.voiceState = data['muted']
              ? VoiceState.muted
              : VoiceState.live;
          person.speaking = data['speaking'];
          notifyListeners();
        }
        break;
      case 'reaction':
        if (data is! Map) return;
        final command = data['command_id'];
        if (command is String && data['identity_id'] is String) {
          if (!_recentReactions.add((room.id, data['identity_id'] as String, command))) return;
          if (_recentReactions.length > 512) _recentReactions.remove(_recentReactions.first);
        }
        final actor = data['identity_id'];
        final emoji = data['emoji'];
        final target = data['message_id'];
        if (target == null && emoji is String && actor != _identity?.id) {
          if(!replay)floating.add(emoji);
          return;
        }
        if (actor is! String ||
            actor.isEmpty ||
            (!replay && actor == (_identity?.id ?? self?.id ?? 'you')) ||
            emoji is! String ||
            emoji.isEmpty ||
            target is! String)
          return;
        final index = room.messages.indexWhere((item) => item.id == target);
        if (index < 0) {
          if(!replay)unawaited(_loadChat(room));
          return;
        }
        if (replay && actor==_identity?.id && _pendingReactions.containsKey((target,emoji))) return;
        if (room.messages[index].isSystem || data['active'] is! bool) return;
        final active = data['active'] as bool;
        if (!_setActor(room.messages[index], emoji, actor, active)) return;
        if(replay)return;
        notifyListeners();
        if (active) _express(room, actor, emoji);
        break;
      case 'playback':
        final state = PlaybackState.fromJson(data as Map<String, dynamic>);
        _applyPlayback(room, state);
        break;
    }
  }

  Future<void> stopScreenShare() async {
    final room=_activeRoom;
    if(!remote || !isHost || room==null)return;
    if(media.publishing){
      await media.stopVideo();
    }else{
      try{
        await _client.setSharing(room.id,{'status':'stopped'});
      }catch(_){
        if(room==_activeRoom)media.screenError='Could not update the room. Try again.';
      }
    }
    if(room==_activeRoom)_refreshRoster(room);
  }

  void leaveRoom() {
    _ticker?.cancel();
    _disconnect();
    final room = _activeRoom;
    if (room != null && remote) {
      final request = isHost
          ? _client.closeRoom(room.id)
          : _client.leaveRoom(room.id);
      unawaited(request.catchError((_) {}));
    }
    if (room != null && remote && isHost) {
      _rooms = _rooms.where((item) => item.id != room.id).toList();
    } else if (room != null && !_solo) {
      room.emptySince = DateTime.now();
      room.playing = false;
      _ensureListed(room);
      _ensureReaper();
    }
    _solo = false;
    _activeRoom = null;
    _resetBuffer();
    notifyListeners();
  }

  /// Make sure a joined room is visible in the server lists without duplicating
  /// it when it already came from [loadHome].
  void _ensureListed(Room room) {
    bool has(List<Room> list) => list.any((r) => r.id == room.id);
    if (!has(_rooms)) _rooms = [room, ..._rooms];
    if (room.isPublic && !has(_publicRooms))
      _publicRooms = [room, ..._publicRooms];
  }

  // ---- dormant-room reaper ------------------------------------------------
  Timer? _reaper;

  void _ensureReaper() {
    _reaper ??= Timer.periodic(const Duration(seconds: 1), (_) => _reap());
  }

  void _stopReaperIfIdle() {
    if (_rooms.any((r) => r.isDormant) || _publicRooms.any((r) => r.isDormant))
      return;
    _reaper?.cancel();
    _reaper = null;
  }

  void _reap() {
    final now = DateTime.now();
    bool changed = false;
    bool anyDormant = false;
    final all = <Room>{..._rooms, ..._publicRooms};
    for (final r in all) {
      final since = r.emptySince;
      if (since == null) continue;
      if (now.difference(since) >= Room.gracePeriod) {
        _rooms.removeWhere((x) => identical(x, r));
        _publicRooms.removeWhere((x) => identical(x, r));
        changed = true;
      } else {
        anyDormant = true;
      }
    }
    // Tick every second while something is counting down so UI stays live.
    if (anyDormant) notifyListeners();
    if (changed) notifyListeners();
    if (!anyDormant && !changed) _stopReaperIfIdle();
  }

  // ---- player controls ----------------------------------------------------
  void setPlaybackRate(double value) {
    final room = _activeRoom;
    if (room == null || !isHost || !kPlaybackSpeeds.contains(value) || room.rate == value) return;
    room.correction = 1;
    room.rate = value;
    unawaited(_pushPlayback(room));
    notifyListeners();
  }

  void suggestAuto(Room room, int revision) {
    if (room != _activeRoom || revision != sourceRevision || _autoOffered ||
        playbackError != null || !room.video.fromYouTube || room.video.isLive ||
        room.quality == 'Auto') return;
    _autoOffered = true;
    _showAuto = true;
    notifyListeners();
  }

  void respondToAuto(Room room, int revision, {required bool accept}) {
    if (room != _activeRoom || revision != sourceRevision || !_showAuto) return;
    _showAuto = false;
    if (accept) {
      setQuality('Auto');
    } else {
      notifyListeners();
    }
  }

  void retryPlayback(Room room) {
    if (room != _activeRoom || playbackError == null || youtubeHandoffId != null) {
      return;
    }
    if (!remote) room.playing = _resumeOnRetry;
    _beginSource();
    notifyListeners();
  }

  void setQuality(String value) {
    final room = _activeRoom;
    if (room == null) return;
    if (value != 'Auto' && room.availableQualities.isNotEmpty &&
        !room.availableQualities.contains(value)) {
      return;
    }
    if (value == room.quality) return;
    room.quality = value;
    if (resolver != null && room.video.fromYouTube) {
      if (!remote && playbackError != null) room.playing = _resumeOnRetry;
      _beginSource();
    } else {
      _showAuto = false;
    }
    notifyListeners();
  }

  void toggleCaptions() {
    final room = _activeRoom;
    if (room == null) return;
    room.captionsOn = !room.captionsOn;
    notifyListeners();
  }

  void toggleLoop() {
    final room = _activeRoom;
    if (room == null || !isHost) return;
    room.loopEnabled = !room.loopEnabled;
    notifyListeners();
  }

  void setPlayerVolume(double value) {
    final room = _activeRoom;
    if (room == null) return;
    room.volume = value.clamp(0, 1);
    notifyListeners();
  }

  /// Swap the video being watched without leaving the room. Host-authoritative.
  void changeVideo(VideoItem video, {bool play = false}) {
    final room = _activeRoom;
    if (room == null || !isHost) return;
    room.queue.removeWhere((item) => item.id == video.id);
    _selectVideo(room, video, play: play);
    notifyListeners();
  }

  void _selectVideo(Room room, VideoItem video, {required bool play}) {
    room.video = video;
    _beginSource();
    room.positionSec = 0;
    _fractionalPosition = 0;
    room.playing = play;
    _scheduledStart?.cancel();
    room.scheduled = remote && play && video.id.length == 11;
    room.pausedForPeer = false;
    unawaited(_pushPlayback(room));
    room.quality = defaultQuality;
    room.availableQualities = const [];
  }

  /// Publish the renditions the current video actually supplies.
  void setAvailableQualities(List<String> values) {
    final room = _activeRoom;
    if (room == null || !room.video.fromYouTube) return;
    if (_sameQualities(room.availableQualities, values)) return;
    room.availableQualities = values;
    notifyListeners();
  }

  bool _sameQualities(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  bool enqueueVideo(VideoItem video, {bool next = false}) {
    final room = _activeRoom;
    if (room == null || !isHost) return false;
    final index = room.queue.indexWhere((item) => item.id == video.id);
    if (index >= 0) {
      if (!next) return false;
      room.queue.removeAt(index);
    }
    room.queue.insert(next ? 0 : room.queue.length, video);
    notifyListeners();
    return true;
  }

  void removeQueuedVideo(VideoItem video) {
    if (!isHost) return;
    _activeRoom!.queue.remove(video);
    notifyListeners();
  }

  void playNext() {
    final room = _activeRoom;
    if (room == null || !isHost || room.queue.isEmpty) return;
    _selectVideo(room, room.queue.removeAt(0), play: true);
    notifyListeners();
  }

  Future<List<VideoItem>> searchVideos(String query) async {
    final text = query.trim();
    if (text.isEmpty && feed.items.isNotEmpty) return feed.items;
    if (resolver != null) return (await resolver!.search(text, null)).items;
    if (_youtube != null) {
      try {
        return await (text.isEmpty
            ? _youtube.trending()
            : _youtube.search(text));
      } on YtException {
        return _service.searchVideos(text);
      }
    }
    return _service.searchVideos(text);
  }

  void _startTicker() {
    _ticker?.cancel();
    _fractionalPosition = 0;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final room = _activeRoom;
      if (room == null ||
          !room.shouldPlay ||
          _connection != ConnectionStatus.connected)
        return;
      final duration = room.video.durationSec;
      _fractionalPosition += room.rate;
      final step = _fractionalPosition.floor();
      if (step == 0) return;
      _fractionalPosition -= step;
      room.positionSec += step;
      if (duration > 0 && room.positionSec >= duration) {
        if (room.loopEnabled) {
          room.positionSec %= duration;
        } else if (room.queue.isNotEmpty) {
          _selectVideo(room, room.queue.removeAt(0), play: true);
        } else {
          room.positionSec = duration;
          room.playing = false;
        }
      }
      notifyListeners();
    });
  }

  void togglePlayback() {
    final room = _activeRoom;
    if (room == null || !isHost) return;
    if (playbackError != null) return retryPlayback(room);
    final duration = room.video.durationSec;
    final replay =
        !room.playing && duration > 0 && room.positionSec >= duration;
    if (replay && resolver != null) {
      _beginSource();
    }
    if (replay) {
      room.positionSec = 0;
      _fractionalPosition = 0;
    }
    room.positionMs = _estimatedPosition(room);
    _positionSample = null;
    room.playing = !room.wantsPlay;
    _scheduledStart?.cancel();
    room.scheduled = remote && room.playing && room.video.id.length == 11;
    room.pausedForPeer = false;
    room.correction = 1;
    unawaited(_pushPlayback(room));
    notifyListeners();
  }

  void seekTo(int seconds) {
    final room = _activeRoom;
    if (room == null || !isHost) return;
    room.positionSec = seconds.clamp(0, room.video.durationSec);
    _positionSample = null;
    room.correction = 1;
    seekRevision++;
    _resetBuffer();
    _fractionalPosition = 0;
    _scheduledStart?.cancel();
    room.scheduled = remote && room.wantsPlay && room.video.id.length == 11;
    unawaited(_pushPlayback(room, seek: true));
    notifyListeners();
  }

  void skip(int delta) {
    final room = _activeRoom;
    if (room == null || !isHost) return;
    seekTo(room.positionSec + delta);
  }

  final _pendingReactions = <(String, String), _ReactionIntent>{};
  final _reactionVersions = <(String, String), int>{};
  final _reactionRooms = <(String, String), Room>{};
  final _recentReactions = <(String, String, String)>{};

  bool _setActor(ChatMessage message, String emoji, String author, bool active) {
    final users = message.reactions.putIfAbsent(emoji, () => <String>{});
    final changed = active ? users.add(author) : users.remove(author);
    if (users.isEmpty) message.reactions.remove(emoji);
    return changed;
  }

  Timer? _reactionNotice;
  bool reactionFailed = false;

  Future<void> toggleReaction(ChatMessage message, String emoji) async {
    final room = _activeRoom;
    if (room == null || message.isSystem || !room.messages.contains(message))
      return;
    emoji = canonicalReaction(emoji);
    final author = _identity?.id ?? self?.id ?? 'you';
    if (!remote) {
      final active = message.reactions[emoji]?.contains(author) != true;
      _setActor(message, emoji, author, active);
      notifyListeners();
      if (active) _express(room, author, emoji);
      return;
    }
    final messageId = message.id.startsWith('pending-') ? message.id.substring(8) : message.id;
    final key = (messageId, emoji);
    if (_reactionRooms[key] != room) {
      _pendingReactions.remove(key);
      _reactionVersions.remove(key);
      _reactionRooms[key] = room;
    }
    final intent = _pendingReactions.putIfAbsent(key,
        () => _ReactionIntent(message.reactions[emoji]?.contains(author) == true));
    intent.desired = !intent.desired;
    _reactionVersions[key] = (_reactionVersions[key] ?? 0) + 1;
    _setActor(message, emoji, author, intent.desired);
    reactionFailed = false;
    _reactionNotice?.cancel();
    notifyListeners();
    await (intent.sending ??= _sendReaction(room, key, author, intent));
  }

  Future<ChatMessage?> _confirmedReactionMessage(Room room, String messageId, bool Function() wanted) async {
    for (var attempt = 0; attempt < 100 && wanted(); attempt++) {
      for (final message in room.messages) {
        if (message.id == messageId) return message;
      }
      if (!room.messages.any((message) => message.id == 'pending-$messageId')) return null;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return null;
  }

  void _reactionFailure() {
    reactionFailed = true;
    _reactionNotice?.cancel();
    _reactionNotice = Timer(const Duration(seconds: 3), () {
      if (_disposed) return;
      reactionFailed = false;
      notifyListeners();
    });
    notifyListeners();
  }

  Future<void> _sendReaction(Room room, (String, String) key, String author, _ReactionIntent intent) async {
    final (messageId, emoji) = key;
    bool current() => !_disposed && room == _activeRoom && _pendingReactions[key] == intent;
    try {
      while (current() && intent.desired != intent.confirmed) {
        ChatMessage? target;
        for (final message in room.messages) {
          if (message.id == messageId) target = message;
        }
        target ??= await _confirmedReactionMessage(room, messageId, () => current() && intent.desired != intent.confirmed);
        if (!current()) return;
        if (target == null) {
          for (final pending in room.messages.where((message) => message.id == 'pending-$messageId')) {
            _setActor(pending, emoji, author, intent.confirmed);
            if (intent.desired != intent.confirmed) _reactionFailure();
          }
          return;
        }
        if (intent.desired == intent.confirmed) break;
        final active = intent.desired;
        final revision = _reactionVersions[key];
        if (_setActor(target, emoji, author, active)) notifyListeners();
        try {
          await _client.react(room.id, messageId: messageId, emoji: emoji, active: active);
        } catch (_) {
          if (!current()) return;
          if (_reactionVersions[key] != revision) continue;
          final currentMessage = room.messages.where((message) => message.id == messageId).firstOrNull;
          if (currentMessage != null) _setActor(currentMessage, emoji, author, intent.confirmed);
          _reactionFailure();
          return;
        }
        if (!current()) return;
        final added = active && !intent.confirmed;
        intent.confirmed = active;
        final currentMessage = room.messages.where((message) => message.id == messageId).firstOrNull;
        if (currentMessage == null) return;
        _setActor(currentMessage, emoji, author, intent.desired);
        if (added && intent.desired) _express(room, author, emoji);
        notifyListeners();
      }
    } finally {
      if (_pendingReactions[key] == intent ||
          (!_pendingReactions.containsKey(key) && _reactionRooms[key] == room)) {
        _pendingReactions.remove(key);
        _reactionVersions.remove(key);
        _reactionRooms.remove(key);
      }
    }
  }

  void sendMessage(String text, {ChatMessage? replyTo}) {
    final room = _activeRoom;
    if (room == null || text.trim().isEmpty) return;
    if (_client.configured) {
      unawaited(_sendMessage(room, text.trim(), replyTo));
      return;
    }
    final me = self;
    room.messages.add(
      ChatMessage(
        id: 'msg-${DateTime.now().microsecondsSinceEpoch}',
        authorId: me?.id ?? 'you',
        authorName: me?.name ?? 'You',
        avatarSeed: me?.avatarSeed ?? 'you',
        text: text.trim(),
        replyTo: replyTo,
        time: DateTime.now(),
        isOwn: true,
        showBarrage: true,
      ),
    );
    notifyListeners();
    _express(room,me?.id ?? 'you',text.trim());
    if (resolver == null && room.participants.length > 1) _maybeAutoReply();
  }

  Future<void> _commands = Future.value();
  int _commandSession = 0;
  int _sending = 0;
  Future<void> _pushPlayback(Room room, {bool seek = false}) {
    if (!remote || !isHost || room.video.id.length != 11) return Future.value();
    final video = room.video.id;
    final position = _estimatedPosition(room);
    final playing = room.wantsPlay;
    final rate = room.rate;
    final session = _commandSession;
    _sending++;
    return _commands = _commands.then((_) async {
      PlaybackState? acknowledged;
      try {
        if (session != _commandSession || room != _activeRoom || !isHost) return;
        final result = await _client.commandPlayback(
          room.id,
          seek: seek,
          videoId: video,
          positionMs: position,
          rate: rate,
          playing: playing,
          expectedRevision: room.playbackRevision,
        );
        if (session != _commandSession) return;
        acknowledged = result;
        if (result.revision >= room.playbackRevision)
          room.playbackRevision = result.revision;
      } catch (_) {
        if (session == _commandSession && room == _activeRoom)
          _system(room, 'Playback change not confirmed. Resyncing…');
      } finally {
        if (session == _commandSession) _sending--;
        if (session == _commandSession && _sending == 0 && room == _activeRoom && isHost) {
          if (acknowledged != null && acknowledged.revision >= room.playbackRevision && !_away) {
            _applyPlayback(room, acknowledged);
          } else {
            unawaited(_sync(room));
          }
        }
      }
    });
  }

  int _chatRequest = 0;
  Future<void> _loadChat(Room room) async {
    final request = ++_chatRequest;
    final generation = _generation;
    try {
      final messages = await _client.chatHistory(room.id);
      if (_activeRoom != room || request != _chatRequest || generation != _generation) return;
      _restoreChat(room,messages);
    } catch (_) {}
  }

  void _restoreChat(Room room,List<ServerChat> messages) {
      final current = {for (final item in room.messages) item.id: item};
      final merged = <String, ChatMessage>{};
      for (final message in messages) {
        final restored = _chatFromServer(message, merged.values);
        final existing = current.remove(message.id);
        if (existing != null && _identity == null)
          restored.reactions.addAll(existing.reactions);
        current.remove('pending-${message.id}');
        merged[message.id] = restored;
      }
      for (final entry in _pendingReactions.entries) {
        final message = merged[entry.key.$1];
        if (message != null) {
          _setActor(message, entry.key.$2, _identity?.id ?? self?.id ?? 'you', entry.value.desired);
        }
      }
      room.messages
        ..clear()
        ..addAll(merged.values)
        ..addAll(
          current.values.where(
            (item) =>
                item.isSystem ||
                item.id.startsWith('pending-') ||
                item.time.isAfter(
                  messages.lastOrNull?.createdAt ??
                      DateTime.fromMillisecondsSinceEpoch(0),
                ),
          ),
        );
      room.messages.sort((first, second) => first.time.compareTo(second.time));
      _trim(room);
      notifyListeners();
  }

  ChatMessage _chatFromServer(
    ServerChat message,
    Iterable<ChatMessage> previous, {
    bool showBarrage = false,
  }) => ChatMessage(
    replyTo: message.replyTo == null
        ? null
        : previous.where((item) => item.id == message.replyTo).firstOrNull,
    id: message.id,
    authorId: message.senderId,
    authorName: message.senderName,
    avatarSeed: message.senderAvatar,
    text: message.body,
    time: message.createdAt.toLocal(),
    isOwn: message.senderId == _identity?.id,
    showBarrage: showBarrage,
  )..reactions.addAll(message.reactions);

  Future<void> _sendMessage(
    Room room,
    String text,
    ChatMessage? replyTo,
  ) async {
    final messageId = _client.newMessageId();
    final pending = ChatMessage(
      id: 'pending-$messageId',
      authorId: _identity?.id ?? 'you',
      authorName: _user?.name ?? 'You',
      avatarSeed: _user?.avatarSeed ?? 'you',
      text: text,
      replyTo: replyTo,
      time: DateTime.now(),
      isOwn: true,
      showBarrage: true,
    );
    room.messages.add(pending);
    notifyListeners();
    try {
      final sent = await _client.sendChat(
        room.id,
        messageId: messageId,
        body: text,
        replyTo: replyTo?.id,
      );
      if (_activeRoom == room) {
        final index = room.messages.indexOf(pending);
        if (index >= 0) {
          room.messages[index] = _chatFromServer(
            sent,
            room.messages,
            showBarrage: true,
          );
          _express(room,sent.senderId,sent.body);
        }
        notifyListeners();
      }
    } catch (_) {
      if (_activeRoom == room && room.messages.remove(pending))
        _system(room, 'Message not confirmed. Check connection.');
    }
  }

  void _maybeAutoReply() {
    final room = _activeRoom;
    if (room == null) return;
    Future<void>.delayed(const Duration(milliseconds: 1600), () {
      if (_activeRoom != room) return;
      final host = room.host;
      room.messages.add(
        ChatMessage(
          id: 'msg-${DateTime.now().microsecondsSinceEpoch}',
          authorId: host?.id ?? 'aarav',
          authorName: host?.name ?? 'Aarav',
          avatarSeed: host?.avatarSeed ?? 'aarav',
          text: 'haha yes 😄',
          time: DateTime.now(),
          showBarrage: true,
        ),
      );
      notifyListeners();
    });
  }

  // ---- participants / voice ----------------------------------------------
  void toggleSelfMute() {
    final me = self;
    if (me == null) return;
    if (remote) {
      if (me.blocked == false && _activeRoom!.allowVoice)
        unawaited(media.toggleMic());
      return;
    }
    me.voiceState =
        me.voiceState == VoiceState.muted ||
            me.voiceState == VoiceState.deafened
        ? VoiceState.live
        : VoiceState.muted;
    me.speaking = false;
    notifyListeners();
  }

  void toggleSelfDeafen() {
    if (remote) {
      if (_activeRoom?.allowVoice == true) unawaited(media.toggleSpeaker());
      return;
    }
    final me = self;
    if (me == null) return;
    me.voiceState = me.voiceState == VoiceState.deafened
        ? VoiceState.live
        : VoiceState.deafened;
    me.speaking = false;
    notifyListeners();
  }

  void setParticipantMuted(String id) {
    final room = _activeRoom;
    if (room == null) return;
    for (final p in room.participants) {
      if (p.id == id) {
        p.voiceState = p.voiceState == VoiceState.muted
            ? VoiceState.live
            : VoiceState.muted;
        p.speaking = false;
      }
    }
    notifyListeners();
  }

  Future<void> moderate(String id, String action) async {
    final room = _activeRoom;
    if (room == null || !canManage) return;
    if (remote) {
      await _client.moderate(room.id, id, action);
      await _roster(room);
      return;
    }
    final target = room.participants.firstWhere((person) => person.id == id);
    switch (action) {
      case 'transfer':
        room.host?.role = Role.member;
        room.hostId = id;
        target.role = Role.host;
      case 'promote':
        target.role = Role.leader;
      case 'demote':
        target.role = Role.member;
      case 'remove':
        room.participants.remove(target);
      case 'release':
        target.blocked = false;
      case 'mute':
      case 'mute_all':
        for (final person in room.participants.where(
          (person) =>
              !person.isYou && (action == 'mute_all' || person == target),
        )) {
          person.blocked = true;
          person.voiceState = VoiceState.muted;
          person.speaking = false;
        }
      case 'end_voice':
        room.allowVoice = false;
      case 'enable_voice':
        room.allowVoice = true;
    }
    notifyListeners();
  }

  void removeParticipant(String id) => unawaited(moderate(id, 'remove'));
  void transferHost(String id) => unawaited(moderate(id, 'transfer'));

  void toggleChat() {
    chatOpen = !chatOpen;
    notifyListeners();
  }

  void togglePeople() {
    peopleOpen = !peopleOpen;
    notifyListeners();
  }

  void setRoomLocked(bool locked) {
    _activeRoom?.locked = locked;
    notifyListeners();
  }

  bool _updatingHistory = false;
  Future<void> setPreserveHistory(bool enabled) async {
    final room = _activeRoom;
    if (room == null || !isHost || _updatingHistory || room.preserveHistory == enabled) return;
    _updatingHistory = true;
    try {
      final preserve = remote
          ? (await _client.setPreserveHistory(room.id, enabled)).preserveHistory
          : enabled;
      if (_activeRoom != room || _disposed) return;
      if (room.preserveHistory != preserve) room.messages.clear();
      room.preserveHistory = preserve;
      notifyListeners();
    } finally {
      _updatingHistory = false;
    }
  }

  void setAllowVoice(bool allow) {
    if (remote && isHost) {
      unawaited(moderate(_user!.id, allow ? 'enable_voice' : 'end_voice'));
      return;
    }
    _activeRoom?.allowVoice = allow;
    notifyListeners();
  }

  void renameRoom(String name) {
    if (_activeRoom == null) return;
    _activeRoom!.name = name;
    notifyListeners();
  }

  // ---- connection simulation (MOCK) --------------------------------------
  Future<void> simulateDrop() async {
    if (_activeRoom == null) return;
    _connection = ConnectionStatus.reconnecting;
    notifyListeners();
    await Future<void>.delayed(const Duration(seconds: 3));
    if (_activeRoom == null) return;
    _connection = ConnectionStatus.connected;
    notifyListeners();
  }

  void setConnection(ConnectionStatus status) {
    _connection = status;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    floating.close();
    _expressions.close();
    _socialTimer?.cancel();
    _disconnect();
    _client.dispose();
    _activeRoom = null;
    _events?.cancel();
    _reactionNotice?.cancel();
    _homeRequest++;
    feed.dispose();
    _youtube?.close();
    _ticker?.cancel();
    _reaper?.cancel();
    _progress.dispose();
    _voiceMeters.dispose();
    appearance.dispose();
    super.dispose();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;

  static AppState of(BuildContext context) {
    if (context.getInheritedWidgetOfExactType<_AppProjection>() != null) {
      return context.dependOnInheritedWidgetOfExactType<_AppProjection>()!.state;
    }
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope not found in tree');
    return scope!.notifier!;
  }
}

class AppUpdates extends StatelessWidget {
  const AppUpdates({super.key, required this.select, required this.child});

  final Object? Function(AppState state) select;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return _AppProjection(state, select(state), child: child);
  }
}

class _AppProjection extends InheritedWidget {
  const _AppProjection(this.state, this.value, {required super.child});
  final AppState state;
  final Object? value;

  @override
  bool updateShouldNotify(_AppProjection oldWidget) {
    if (state != oldWidget.state || value == null) return true;
    final previous = oldWidget.value;
    final current = value;
    if (previous is List<Object?> && current is List<Object?>) {
      return !listEquals(previous, current);
    }
    return previous != current;
  }
}
