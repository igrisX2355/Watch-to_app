import 'playback_relay.dart';
import 'room_player.dart';

class NativeCore {
  static Future<RoomPlayer?> roomPlayer() async => null;
  static Future<PlaybackRelay> prepareRelay(Map<String, Object> args) => throw UnsupportedError('Windows only');
  static void invalidateStream(String id) {}
  static int takeStreamStatus(Object player) => 0;
  static Future<void> loadStream(Object player, String url) => throw UnsupportedError('Android only');
  static Future<void> initializeStreams(Object player) => throw UnsupportedError('Android only');
  static Future<Map<String, dynamic>> search(String query, String? cursor) => throw UnsupportedError('Native only');
  static Future<Map<String, dynamic>> stream(String id, {int? maxHeight, bool? windowsHls}) => throw UnsupportedError('Android only');
}
