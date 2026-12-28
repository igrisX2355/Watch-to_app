import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'room_player.dart';

typedef _Handle = Pointer<Void>;
typedef _Text = Pointer<Utf8>;

Future<void> _worker((SendPort, String) input) async {
  final (parent, path) = input;
  final requests = ReceivePort();
  final output = calloc<_Handle>();
  try {
    final library = DynamicLibrary.open(path);
    final create = library
        .lookupFunction<
          _Handle Function(Pointer<_Handle>),
          _Handle Function(Pointer<_Handle>)
        >('watchto_player_create_v1');
    final call = library
        .lookupFunction<
          _Text Function(_Handle, _Text),
          _Text Function(_Handle, _Text)
        >('watchto_player_call_v1');
    final destroy = library
        .lookupFunction<Void Function(_Handle), void Function(_Handle)>(
          'watchto_player_destroy_v1',
        );
    final free = library
        .lookupFunction<Void Function(_Text), void Function(_Text)>(
          'watchto_free_v1',
        );
    final player = create(output);
    if (player == nullptr) throw StateError('Player unavailable');
    try {
      parent.send((requests.sendPort, output.value.address));
      await for (final message in requests) {
        if (message == null) break;
        final (reply, args) = message as (SendPort, List<String>);
        final command = jsonEncode(args).toNativeUtf8();
        final result = call(player, command);
        try {
          reply.send(
            result == nullptr ? null : jsonDecode(result.toDartString()),
          );
        } finally {
          free(result);
          malloc.free(command);
        }
      }
    } finally {
      destroy(player);
    }
  } on Object {
    parent.send(null);
  } finally {
    calloc.free(output);
    requests.close();
  }
}

class WindowsPlayer extends RoomPlayer {
  WindowsPlayer._(this._port, this.texture);
  @visibleForTesting
  WindowsPlayer.forTesting(SendPort port, int texture) : this._(port, texture);
  static const _channel = MethodChannel('watchto/player');
  final SendPort _port;
  @override
  final int texture;
  @override
  final ValueNotifier<({int width, int height})> dimensions = ValueNotifier((
    width: 0,
    height: 0,
  ));
  @override
  double avsync = 0;
  @override
  double sourceFps = 0;
  @override
  int droppedFrames = 0;
  Timer? _timer;
  bool _polling = false;
  bool _closed = false;
  int _revision = 0;
  ({String url, bool hls, bool live})? _source;

  static Future<WindowsPlayer?> create(String path) async {
    final pending = _connect(path);
    return pending.timeout(
      const Duration(seconds: 7),
      onTimeout: () {
        pending.then((latePlayer) => latePlayer?.dispose()).ignore();
        return null;
      },
    );
  }

  static Future<WindowsPlayer?> _connect(String path) async {
    final ready = ReceivePort();
    SendPort? port;
    try {
      await Isolate.spawn(_worker, (
        ready.sendPort,
        path,
      ), onExit: ready.sendPort);
      final result = await ready.first;
      if (result == null) return null;
      final (worker, handle) = result as (SendPort, int);
      port = worker;
      final id = await _channel.invokeMethod<int>('attach', [handle]);
      if (id == null) throw StateError('Missing texture');
      return WindowsPlayer._(worker, id);
    } on Object {
      port?.send(null);
      debugPrint(
        'Native Windows renderer unavailable; using compatibility renderer',
      );
      return null;
    } finally {
      ready.close();
    }
  }

  Future<Map<String, dynamic>> _request(List<String> args) async {
    if (_closed) throw StateError('Player closed');
    final reply = ReceivePort();
    try {
      _port.send((reply.sendPort, args));
      final result = await reply.first.timeout(const Duration(seconds: 5));
      if (result is! Map<String, dynamic> || result['ok'] == false) {
        throw StateError('Player command failed');
      }
      return result;
    } finally {
      reply.close();
    }
  }

  Future<void> _poll() async {
    if (_closed || _polling) return;
    _polling = true;
    final revision = _revision;
    try {
      final data = await _request(const []);
      if (_closed || revision != _revision || data.isEmpty) return;
      if (data['error'] == true) throw StateError('Playback failed');
      if (data['completed'] == true) {
        _timer?.cancel();
        state = state.copyWith(
          completed: true,
          playing: false,
          buffering: false,
        );
        completedController.add(true);
        return;
      }
      double number(String key) => (data[key] as num?)?.toDouble() ?? 0;
      Duration time(String key) =>
          Duration(milliseconds: (number(key) * 1000).round());
      final width = number('width').round();
      final height = number('height').round();
      final audio = number('sampleRate').round();
      avsync = number('avsync');
      sourceFps = number('fps');
      droppedFrames = number('dropped').round();
      final old = state;
      state = state.copyWith(
        position: time('position'),
        duration: time('duration'),
        buffer: time('buffer'),
        playing: data['playing'] == true,
        buffering: data['buffering'] == true,
        bufferingPercentage: number('percentage'),
        width: width,
        height: height,
        audioParams: AudioParams(sampleRate: audio > 0 ? audio : null),
      );
      if (width > 0 &&
          height > 0 &&
          dimensions.value != (width: width, height: height)) {
        dimensions.value = (width: width, height: height);
        unawaited(
          _channel
              .invokeMethod<void>('resize', [texture, width, height])
              .catchError((Object _) {}),
        );
      }
      if (old.width != width) widthController.add(width);
      if (old.height != height) heightController.add(height);
      if (old.audioParams != state.audioParams) {
        audioParamsController.add(state.audioParams);
      }
      if (old.duration != state.duration) {
        durationController.add(state.duration);
      }
      if (old.position != state.position) {
        positionController.add(state.position);
      }
      if (old.buffer != state.buffer) bufferController.add(state.buffer);
      if (old.buffering != state.buffering) {
        bufferingController.add(state.buffering);
      }
      if (old.bufferingPercentage != state.bufferingPercentage) {
        bufferingPercentageController.add(state.bufferingPercentage);
      }
      if (old.playing != state.playing) playingController.add(state.playing);
    } on Object {
      if (!_closed && revision == _revision) {
        _timer?.cancel();
        errorController.add('Native playback failed');
      }
    } finally {
      _polling = false;
    }
  }

  void _reset() {
    if (_closed) throw StateError('Player closed');
    _revision++;
    _timer?.cancel();
    avsync = 0;
    sourceFps = 0;
    droppedFrames = 0;
    dimensions.value = (width: 0, height: 0);
    state = state.copyWith(
      width: 0,
      height: 0,
      position: Duration.zero,
      duration: Duration.zero,
      buffer: Duration.zero,
      buffering: false,
      bufferingPercentage: 0,
      completed: false,
      playing: false,
      audioParams: const AudioParams(),
    );
    completedController.add(false);
    widthController.add(0);
    heightController.add(0);
    audioParamsController.add(state.audioParams);
  }

  @override
  Future<void> load(
    String url,
    Duration? start, {
    required bool hls,
    required bool live,
  }) async {
    _reset();
    final revision = _revision;
    _source = (url: url, hls: hls, live: live);
    final options = [
      'pause=yes',
      if (hls && !live) 'demuxer-lavf-analyzeduration=0.8',
      if (start != null && !live) 'start=${start.inMilliseconds / 1000}',
    ];
    await _request(['loadfile', url, 'replace', '-1', options.join(',')]);
    if (_closed || revision != _revision) return;
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _poll());
    unawaited(_poll());
  }

  @override
  Future<void> configure(Map<String, String> settings) async {
    final revision = _revision;
    for (final entry in settings.entries) {
      if (_closed || revision != _revision) return;
      await _request(['set', entry.key, entry.value]);
    }
  }

  @override
  Future<void> stop() async {
    _reset();
    _source = null;
    await _request(['stop']);
  }

  @override
  Future<void> play() async {
    final revision = _revision;
    if (state.completed) {
      await seekTo(Duration.zero, keyframes: false);
      if (_closed || _revision != revision + 1) return;
    }
    await configure({'pause': 'no'});
  }

  @override
  Future<void> pause() => configure({'pause': 'yes'});
  @override
  Future<void> seekTo(Duration position, {required bool keyframes}) async {
    final source = _source;
    if (state.completed && source != null) {
      return load(source.url, position, hls: source.hls, live: source.live);
    }
    await _request([
      'seek',
      '${position.inMilliseconds / 1000}',
      keyframes ? 'absolute+keyframes' : 'absolute+exact',
    ]);
  }

  @override
  Future<void> seek(Duration duration) => seekTo(duration, keyframes: false);
  @override
  Future<void> setVolume(double volume) async {
    await configure({'volume': '$volume'});
    state = state.copyWith(volume: volume);
  }

  @override
  Future<void> setRate(double rate) async {
    await configure({'speed': '$rate'});
    state = state.copyWith(rate: rate);
  }

  @override
  Future<void> setPlaylistMode(PlaylistMode playlistMode) async {
    await configure({
      'loop-file': playlistMode == PlaylistMode.single ? 'inf' : 'no',
    });
    state = state.copyWith(playlistMode: playlistMode);
  }

  @override
  Future<void> setAudioTrack(AudioTrack track) async {
    await _request(['audio-add', track.id, 'select']);
  }

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    await _request(
      track.uri ? ['sub-add', track.id, 'select'] : ['set', 'sid', track.id],
    );
  }

  @override
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    _timer?.cancel();
    try {
      try {
        await _channel.invokeMethod<void>('detach', [texture]);
      } on PlatformException {
        await _channel.invokeMethod<void>('detach', [texture]);
      }
      _port.send(null);
    } finally {
      dimensions.dispose();
      await super.dispose();
    }
  }
}
