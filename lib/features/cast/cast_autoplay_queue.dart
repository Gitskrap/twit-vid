import 'dart:async';
import '../../core/models/tweet.dart';
import '../player/verified_video_durations.dart';
import '../player/temporary_playback_failures.dart';

/// Picks the next eligible item without repeating clips that have been cast
/// during this session. The ordering follows the active screen's playlist.
Tweet? nextCastVideo(
  String currentId,
  Iterable<Tweet> playlist,
  Set<String> alreadyCast,
) {
  final items = playlist.toList();
  if (items.isEmpty) return null;
  final currentIndex = items.indexWhere((item) => item.id == currentId);
  if (currentIndex < 0) return null;
  for (var i = currentIndex + 1; i < items.length; i++) {
    final item = items[i];
    if (alreadyCast.contains(item.id) || verifiedVideoDurations.isShort(item.id) ||
        temporaryPlaybackFailures.contains(item.id) ||
        !item.isVideo ||
        item.mediaUrls.isEmpty ||
        (item.durationMs != null && item.durationMs! <= 15000)) {
      continue;
    }
    return item;
  }
  return null;
}

/// A stale finish during LOAD or before the new session has actually played
/// must not advance the queue.
bool isConfirmedCastFinish({
  required bool loading,
  required bool confirmedPlaying,
  required int? expectedSession,
  required int reportedSession,
  required bool idle,
  required bool finished,
}) => !loading && confirmedPlaying && expectedSession != null &&
    expectedSession == reportedSession && idle && finished;

/// The receiver still shows the previous item while LOAD is pending. A
/// request to return to that item must supersede the in-flight selection.
class CastSelections {
  int _revision = 0;
  Completer<void>? _interrupted;
  int get revision => _revision;
  Future<void> get interrupted => (_interrupted ??= Completer<void>()).future;

  bool request(String id, {required String? confirmed, required bool busy}) {
    if (!busy && id == confirmed) return false;
    invalidate();
    return true;
  }

  void invalidate() {
    _revision++;
    _interrupted?.complete();
    _interrupted = null;
  }
}

Future<bool> canAutoCast(Tweet video, Future<int?> Function(Tweet) measure) async {
  if (temporaryPlaybackFailures.contains(video.id)) return false;
  final duration = verifiedVideoDurations.measured(video.id) ?? video.durationMs;
  if (duration != null && duration > 0) return duration > 15000;
  final actual = await measure(video);
  return actual != null && actual > 15000;
}
