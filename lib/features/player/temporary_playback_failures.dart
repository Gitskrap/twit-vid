/// A short-lived, in-memory quarantine. Not a dislike or permanent deletion.
/// Saved favorites remain available for explicit manual playback.
class TemporaryPlaybackFailures {
  TemporaryPlaybackFailures({DateTime Function()? now,
    this.duration = const Duration(minutes: 30)}) : _now = now ?? DateTime.now;
  final DateTime Function() _now;
  final Duration duration;
  final _until = <String, DateTime>{};
  void mark(String id) {
    final now = _now();
    _until.removeWhere((_, end) => !end.isAfter(now));
    _until[id] = now.add(duration);
    if (_until.length > 1000) _until.remove(_until.keys.first);
  }
  bool contains(String id) {
    final end = _until[id];
    if (end == null) return false;
    if (end.isAfter(_now())) return true;
    _until.remove(id);
    return false;
  }
  void clear(String id) {
    _until.remove(id);
  }
}
final temporaryPlaybackFailures = TemporaryPlaybackFailures();
