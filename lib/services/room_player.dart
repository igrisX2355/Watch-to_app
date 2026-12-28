import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

abstract class RoomPlayer extends PlatformPlayer {
  RoomPlayer()
    : super(configuration: const PlayerConfiguration(title: 'Watchto'));
  int get texture;
  ValueListenable<({int width, int height})> get dimensions;
  double get avsync;
  double get sourceFps;
  int get droppedFrames;
  Future<void> configure(Map<String, String> settings);
  Future<void> load(
    String url,
    Duration? start, {
    required bool hls,
    required bool live,
  });
  Future<void> seekTo(Duration position, {required bool keyframes});
}
