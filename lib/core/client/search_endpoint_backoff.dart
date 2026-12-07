/// A small, local circuit breaker for X SearchTimeline. Cursor ownership
/// remains with its original operation; an unavailable cursor is exhausted,
/// not transferred to another operation. No automatic retries during cooldown.
class SearchEndpointBackoff {
  SearchEndpointBackoff({DateTime Function()? now}) : _now = now ?? DateTime.now;
  final DateTime Function() _now;
  final _blocked = <(String, String), DateTime>{};
  DateTime? _retryAt;
  bool get coolingDown => _retryAt?.isAfter(_now()) == true;
  bool available((String, String) operation) =>
      _blocked[operation]?.isAfter(_now()) != true;

  void rejected((String, String) operation, int status) {
    final Duration? delay = switch (status) {
      404 || 405 || 410 => const Duration(minutes: 5),
      400 || 422 => const Duration(seconds: 20),
      _ => null,
    };
    if (delay != null) _blocked[operation] = _now().add(delay);
  }

  void pause(Duration delay) {
    final until = _now().add(delay);
    if (_retryAt == null || until.isAfter(_retryAt!)) _retryAt = until;
  }

  void succeeded((String, String) operation) {
    _blocked.remove(operation);
    _retryAt = null;
  }

  void reset() {
    _blocked.clear();
    _retryAt = null;
  }
}
