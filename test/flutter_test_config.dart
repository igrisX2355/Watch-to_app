import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final font = Platform.environment['WATCHTO_TEST_ROBOTO'];
  if (font != null) {
    TestWidgetsFlutterBinding.ensureInitialized();
    setUpAll(() async {
      final bytes = ByteData.sublistView(await File(font).readAsBytes());
      await (FontLoader('Roboto')..addFont(Future.value(bytes))).load();
    });
  }
  await testMain();
}
