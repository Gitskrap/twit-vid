/// Ephemeral duration index from the actual media player. Never store IDs
/// in exported diagnostics or use this as a user reaction.
class VerifiedVideoDurations {
  final _durations = <String, int>{};
  bool update(String id, int milliseconds) {
    if (milliseconds <= 0 || _durations[id] == milliseconds) return false;
    _durations[id] = milliseconds;
    if (_durations.length > 2000) _durations.remove(_durations.keys.first);
    return true;
  }
  int? measured(String id) => _durations[id];
  bool isShort(String id) {
    final ms = _durations[id];
    return ms != null && ms <= 15000;
  }
}
final verifiedVideoDurations = VerifiedVideoDurations();
