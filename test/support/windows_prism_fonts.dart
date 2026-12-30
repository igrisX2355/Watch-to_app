import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' as flutter_test;

void windowsPrismTestWidgets(
  String description,
  flutter_test.WidgetTesterCallback callback, {
  bool? skip,
}) => flutter_test.testWidgets(
  description,
  callback,
  skip: skip,
  variant: flutter_test.TargetPlatformVariant.only(TargetPlatform.windows),
);

Future<void> loadWindowsPrismFonts() async {
  final font = File(
    Platform.isWindows
        ? '${Platform.environment['WINDIR']}/Fonts/segoeui.ttf'
        : '/system/fonts/Roboto-Regular.ttf',
  );
  if (!font.existsSync()) return;
  final bytes = font.readAsBytesSync();
  for (final family in ['Segoe UI', 'Roboto']) {
    await (FontLoader(
      family,
    )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  }
}
