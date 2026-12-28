import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef OpeningPlanner = List<int> Function(List<double>, Duration);

class NativeOpening {
  NativeOpening(DynamicLibrary library)
    : _plan = library.lookupFunction<
        UintPtr Function(Pointer<Double>, UintPtr, Uint64, Pointer<Uint32>, UintPtr),
        int Function(Pointer<Double>, int, int, Pointer<Uint32>, int)
      >('watchto_opening_v1');

  final int Function(Pointer<Double>, int, int, Pointer<Uint32>, int) _plan;
  static final _windows = NativeOpening(DynamicLibrary.open(
    '${File(Platform.resolvedExecutable).parent.path}\\watchto_playback.dll',
  ));

  static List<int> plan(List<double> durations, Duration start) {
    if (!Platform.isWindows) return const [];
    try {
      return _windows.select(durations, start);
    } on ArgumentError {
      return const [];
    }
  }

  List<int> select(List<double> durations, Duration start) {
    if (start.isNegative || durations.isEmpty || durations.length > 60000) {
      return const [];
    }
    final input = calloc<Double>(durations.length);
    final output = calloc<Uint32>(5);
    try {
      input.asTypedList(durations.length).setAll(0, durations);
      final count = _plan(input, durations.length, start.inMilliseconds, output, 5);
      if (count < 0 || count > 5) return const [];
      return output.asTypedList(count).toList();
    } finally {
      calloc.free(output);
      calloc.free(input);
    }
  }
}
