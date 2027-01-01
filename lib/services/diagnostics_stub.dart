import 'package:flutter/foundation.dart';

class WindowsDiagnostics extends ChangeNotifier {
  static final instance = WindowsDiagnostics();
  bool get available => false;
  bool get running => false;
  bool get exporting => false;
  String? get exportedPath => null;
  String? get failure => null;
  void start() {}
  Future<void> stopAndExport() async {}
  static void record(String name, Map<String, Object?> values) {}
}
