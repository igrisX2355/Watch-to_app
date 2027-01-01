import 'dart:convert';
import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// Only invoke on a worker isolate: endpoint discovery may block in WASAPI.
Map<String, dynamic> windowsMediaCommand(
  String action, [
  Map<String, Object?> fields = const {},
]) {
  final library = DynamicLibrary.open('watchto_media.dll');
  final command = library
      .lookupFunction<
        Pointer<Utf8> Function(Pointer<Utf8>),
        Pointer<Utf8> Function(Pointer<Utf8>)
      >('watchto_command');
  final release = library
      .lookupFunction<
        Void Function(Pointer<Utf8>),
        void Function(Pointer<Utf8>)
      >('watchto_free');
  final request = jsonEncode({'action': action, ...fields}).toNativeUtf8();
  try {
    final response = command(request);
    try {
      return jsonDecode(response.toDartString()) as Map<String, dynamic>;
    } finally {
      release(response);
    }
  } finally {
    malloc.free(request);
  }
}
