import 'dart:ffi';
import 'dart:io' show File, Platform;

import 'package:flutter/services.dart';

import 'package:ffi/ffi.dart';
import 'package:media_kit/media_kit.dart';

import 'windows_playback.dart';
import 'windows_extractor.dart';
import 'windows_player.dart';
import 'room_player.dart';

typedef _Text = Pointer<Utf8>;
typedef _Open =
    Pointer<
      NativeFunction<Int32 Function(Pointer<Void>, _Text, Pointer<Void>)>
    >;

class NativeCore {
  static Future<RoomPlayer?> roomPlayer() async {
    if (!Platform.isWindows || _windows.jobs == null) return null;
    return WindowsPlayer.create('${File(Platform.resolvedExecutable).parent.path}\\watchto_playback.dll');
  }
  static const _streamChannel = MethodChannel('watchto/stream');
  static final _windows = WindowsPlayback.load();
  static final _extractor = WindowsExtractor();
  static final _library = DynamicLibrary.open('libwatchto_core.so');
  static Future<WindowsRelay> prepareRelay(Map<String, Object> args) =>
      WindowsRelay.prepare(_windows.jobs!, args);
  static final _handles = Expando<int>();
  static final _takeStatus = _library
      .lookupFunction<Uint16 Function(UintPtr), int Function(int)>(
        'watchto_mpv_take_status',
      );

  static int takeStreamStatus(Player player) {
    final handle = _handles[player];
    return handle == null ? 0 : _takeStatus(handle);
  }

  static Future<void> loadStream(Player player, String url) =>
      (player.platform as NativePlayer).command(['loadfile', url, 'replace']);

  static Future<void> initializeStreams(Player player) async {
    if (!Platform.isWindows) {
      final handle = await player.handle;
      registerStreams(handle);
      _handles[player] = handle;
      _takeStatus(handle);
    }
    final native = player.platform as NativePlayer;
    await native.setProperty('video-sync', 'audio');
    await native.setProperty('framedrop', 'vo');
    await native.setProperty('hr-seek-framedrop', 'yes');
    await native.setProperty('cache', 'yes');
    await native.setProperty('cache-on-disk', 'no');
    await native.setProperty('demuxer-max-bytes', '${64 * 1024 * 1024}');
    await native.setProperty('demuxer-max-back-bytes', '${8 * 1024 * 1024}');
    await native.setProperty('cache-secs', '45');
    await native.setProperty('demuxer-readahead-secs', '30');
    await native.setProperty('cache-pause', 'yes');
    await native.setProperty('cache-pause-initial', 'yes');
    await native.setProperty('cache-pause-wait', '2');
    await native.setProperty('network-timeout', '12');
    await native.setProperty(
      'user-agent',
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
    );
    await native.setProperty(
      'http-header-fields',
      'Referer: https://www.youtube.com/,Origin: https://www.youtube.com',
    );
  }

  static void registerStreams(int handle) {
    final mpv = DynamicLibrary.open(
      Platform.environment['LIBMPV_LIBRARY_PATH'] ??
          (Platform.isWindows ? 'libmpv-2.dll' : 'libmpv.so'),
    );
    final register = mpv
        .lookupFunction<
          Int32 Function(Pointer<Void>, _Text, Pointer<Void>, _Open),
          int Function(Pointer<Void>, _Text, Pointer<Void>, _Open)
        >('mpv_stream_cb_add_ro');
    final _Open open = _library.lookup('watchto_mpv_open');
    final protocol = 'watchto'.toNativeUtf8();
    try {
      final context = Pointer<Void>.fromAddress(handle);
      if (register(context, protocol, context, open) < 0) {
        throw StateError('Cannot register libmpv stream reader');
      }
    } finally {
      malloc.free(protocol);
    }
  }

  static Future<dynamic> _invoke(String method, Map<String, Object> args) =>
      Platform.isWindows
      ? _extractor.invoke(method, args)
      : _streamChannel.invokeMethod<dynamic>(method, args);

  static Future<Map<String, dynamic>> search(
    String query,
    String? cursor,
  ) async {
    final data = await _invoke(query.isEmpty ? 'trending' : 'search', {
      'query': query,
      if (cursor != null) 'cursor': cursor,
    });
    return Map<String, dynamic>.from(data as Map);
  }

  static Future<Map<String, dynamic>> stream(
    String id, {
    int? maxHeight,
    bool? windowsHls,
  }) async {
    final method = switch (Platform.isWindows ? windowsHls : null) {
      true => 'resolveHls',
      false => 'resolveTracks',
      null => 'resolve',
    };
    final data = await _invoke(method, {'id': id, 'maxHeight': maxHeight ?? 0});
    if (data == null || data['id'] != id) {
      throw const FormatException('Invalid video response');
    }
    return Map<String, dynamic>.from(data);
  }

  static void invalidateStream(String id) {
    _invoke('invalidate', {'id': id}).ignore();
  }
}
