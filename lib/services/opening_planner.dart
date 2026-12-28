typedef OpeningPlanner = List<int> Function(List<double>, Duration);

class NativeOpening {
  static List<int> plan(List<double> durations, Duration start) {
    if (start.isNegative || durations.length > 60000) return const [];
    final selected = <int>[];
    var elapsed = 0.0;
    var count = 0;
    for (final (index, seconds) in durations.indexed) {
      if (!seconds.isFinite || seconds < 0 || (index > 0 && seconds == 0))
        return const [];
      if (seconds > 0) {
        elapsed += seconds;
        if (elapsed * 1000 <= start.inMilliseconds) {
          if (selected.isEmpty ||
              (selected.length == 1 && durations.first == 0))
            selected.add(index);
          continue;
        }
        count++;
      }
      selected.add(index);
      if (count == 3) break;
    }
    return selected;
  }
}
