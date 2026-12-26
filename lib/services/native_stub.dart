class NativeCore {
  static void invalidateStream(String id) {}
  static int takeStreamStatus(Object player) => 0;
  static Future<void> loadStream(Object player, String url) => throw UnsupportedError('Android only');
  static Future<void> initializeStreams(Object player) => throw UnsupportedError('Android only');
  static Future<List<Map<String, dynamic>>> trending() => throw UnsupportedError('Android only');
  static Future<List<Map<String, dynamic>>> search(String query) => throw UnsupportedError('Android only');
  static Future<Map<String, dynamic>> stream(String id, {int? maxHeight}) => throw UnsupportedError('Android only');
}
