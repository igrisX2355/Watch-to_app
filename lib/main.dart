import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'app.dart';

import 'package:media_kit/media_kit.dart';

import 'services/stream_resolver.dart';
import 'services/yt_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  nativePlayback =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.windows);
  if (nativePlayback && defaultTargetPlatform == TargetPlatform.android) {
    MediaKit.ensureInitialized();
  }
  runApp(WatchtoApp(youtube: nativePlayback ? null : YtService()));
}
