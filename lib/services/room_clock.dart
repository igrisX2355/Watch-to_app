class RoomClock {
  final _timer = Stopwatch()..start();
  final _samples = <({int delay, int offset})>[];

  int get now => _timer.elapsedMilliseconds;
  int? get serverNow {
    if (_samples.isEmpty) return null;
    final best = _samples.reduce(
      (first, next) => first.delay <= next.delay ? first : next,
    );
    return now + best.offset;
  }

  void reset() => _samples.clear();

  void sample(int start, int end, int serverTime) {
    final delay = end - start;
    if (delay < 0 || delay > 2000) return;
    _samples.add((delay: delay, offset: serverTime - (start + end) ~/ 2));
    if (_samples.length > 8) _samples.removeAt(0);
  }
}

({bool seek, double factor}) driftCorrection(
  int deltaMs, {
  required bool playing,
}) {
  if (deltaMs.abs() <= 250) return (seek: false, factor: 1.0);
  if (!playing || deltaMs.abs() > 1200) return (seek: true, factor: 1.0);
  return (seek: false, factor: deltaMs > 0 ? 1.05 : 0.95);
}
