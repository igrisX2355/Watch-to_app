import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'app.dart';
import 'soul_night/frame_profile.dart';

import 'services/stream_resolver.dart';
import 'services/yt_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (kProfileMode) startFrameProfile();
  nativePlayback =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.windows);
  runApp(WatchtoApp(youtube: nativePlayback ? null : YtService()));
}
