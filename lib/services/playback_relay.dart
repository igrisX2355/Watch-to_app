abstract interface class PlaybackRelay {
  List<String> get urls;
  int get failure;
  void close();
}
