class LocalHlsServer {
  static Future<void> ensureStarted() async {}
  static String register(String text) => throw UnsupportedError('Android only');
  static Future<String> registerHighResolution(
    String variant,
    String audioUrl,
  ) => throw UnsupportedError('Android only');
  static void release(String key) {}
}
