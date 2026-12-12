import 'dart:async';

/// One startup budget per visible attempt, including the duration probe.
/// A late result from an earlier open must not affect its successor.
class PlaybackDeadline {
  Timer? _timer;
  int _generation = 0;
  int get generation => _generation;

  void invalidate() {
    _timer?.cancel();
    _timer = null;
    _generation++;
  }

  void arm(void Function() onTimeout, {Duration elapsed = Duration.zero}) {
    if (_timer != null) return;
    final token = generation;
    _timer = Timer(const Duration(seconds: 6) - elapsed, () {
      if (token != generation) return;
      _timer = null;
      onTimeout();
    });
  }
}
