#pragma once

#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <map>
#include <memory>

class PlaybackBridge {
 public:
  PlaybackBridge(flutter::FlutterEngine* engine, HWND window);
  ~PlaybackBridge();

 private:
  struct Surface;
  void Fullscreen(bool enable);
  HWND window_;
  WINDOWPLACEMENT placement_{};
  LONG_PTR style_ = 0;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
  std::map<int64_t, std::shared_ptr<Surface>> surfaces_;
};
