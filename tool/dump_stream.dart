import 'dart:io';
import 'package:watchto/services/native_core.dart';
Future<void> main(List<String> args) async {
  final id = args.isEmpty ? 'xgSpG8UmStk' : args[0];
  final h = args.length > 1 ? int.parse(args[1]) : 360;
  final data = await NativeCore.stream(id, maxHeight: h);
  stdout.writeln('keys=${data.keys.toList()}');
  stdout.writeln('quality=${data['quality']} resolution=${data['resolution']} source=${data['source']} audioUrl=${data['hlsAudioUrl'] != null}');
  final master = data['hlsMaster'] as String? ?? '';
  final redacted = master.replaceAll(RegExp(r'https?://\S+'), '[URL]');
  stdout.writeln('--- master ---');
  stdout.writeln(redacted);
  exit(0);
}
