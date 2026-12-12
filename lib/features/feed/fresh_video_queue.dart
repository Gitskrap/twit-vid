import '../../core/models/tweet.dart';
import '../../core/models/local_video_reaction.dart';
import 'local_recommendation_profile.dart';
import '../player/temporary_playback_failures.dart';
import '../player/verified_video_durations.dart';

bool wasViewed(Tweet video, Set<String> history) =>
    history.contains(video.id) || (video.mediaKey?.isNotEmpty == true &&
      history.contains('media:${video.mediaKey}'));

/// The player owns the current index. Existing clips must stay in the exact
/// same order while new recommendations are appended to the end.
List<Tweet> appendFreshVideos(
  Iterable<Tweet> existing,
  Iterable<Tweet> candidates, {
  Set<String> viewedIds = const <String>{},
  int? maxAdded,
}) {
  final output = List<Tweet>.from(existing);
  final ids = output.map((t) => t.id).toSet();
  final mediaKeys = output
      .map((t) => t.mediaKey)
      .whereType<String>()
      .where((key) => key.isNotEmpty)
      .toSet();
  final mediaUrls = output
      .where((t) => t.mediaUrls.isNotEmpty)
      .map((t) => _stableMediaPath(t.mediaUrls.first))
      .toSet();

  var added = 0;
  for (final candidate in diversifyAuthors(candidates, previous: output)) {
    if (!candidate.isVideo || candidate.mediaUrls.isEmpty ||
        (candidate.durationMs != null && candidate.durationMs! <= 15000) ||
        verifiedVideoDurations.isShort(candidate.id) || temporaryPlaybackFailures.contains(candidate.id) || wasViewed(candidate, viewedIds) || ids.contains(candidate.id)) {
      continue;
    }
    final key = candidate.mediaKey;
    final media = _stableMediaPath(candidate.mediaUrls.first);
    if ((key != null && key.isNotEmpty && mediaKeys.contains(key)) ||
        mediaUrls.contains(media)) continue;

    ids.add(candidate.id);
    if (key != null && key.isNotEmpty) mediaKeys.add(key);
    mediaUrls.add(media);
    output.add(candidate);
    added++;
    if (maxAdded != null && added >= maxAdded) break;
  }
  return output;
}

String _stableMediaPath(String url) {
  // Uri.replace(query: null) preserves the original query. Strip the
  // expiring signature explicitly so the same media is not shown twice.
  return url.split(RegExp(r'[?#]')).first;
}

/// Positive creator affinity is a fallback signal independent of captions.
/// Keep exact dislike, topic blacklist and duration filters at the caller.
Set<String> positiveDiscoveryAuthors(Map<String, LocalVideoReaction> reactions, Iterable<Tweet> watched) {
  String handle(String value) => value.replaceFirst('@', '').toLowerCase();
  final positive = <String>{for (final r in reactions.values) if (r.value == 1) handle(r.author)};
  final counts = <String, int>{};
  for (final video in watched) {
    final author = handle(video.userHandle);
    final seconds = video.watchedSeconds ?? 0;
    final duration = video.durationMs ?? 0;
    if (seconds < 7 || reactions[video.id]?.value == -1) continue;
    counts[author] = (counts[author] ?? 0) + 1;
    if (duration > 0 && seconds * 1000 / duration >= .4) positive.add(author);
  }
  positive.addAll(counts.entries.where((e) => e.value >= 2).map((e) => e.key));
  return positive.where((h) => RegExp(r'^[a-z0-9_]{1,15}$').hasMatch(h)).toSet();
}

/// Cache fallback only admits a matching topic or positively signaled creator.
/// Topic matches remain first; no unrelated arbitrary cached content.
List<Tweet> cachedVideosMatchingTopics(
  Iterable<Tweet> candidates,
  Iterable<String> personalizedTopics, {
  Set<String> positiveAuthors = const <String>{},
}) {
  final topics = personalizedTopics
      .map((topic) => topic.replaceFirst(RegExp(r'^#+'), '').toLowerCase())
      .where((topic) => topic.length >= 2)
      .toSet();
  if (topics.isEmpty && positiveAuthors.isEmpty) return const <Tweet>[];
  final topical = <Tweet>[];
  final creator = <Tweet>[];
  for (final video in candidates) {
    if (!video.isVideo || video.mediaUrls.isEmpty || verifiedVideoDurations.isShort(video.id) ||
        (video.durationMs != null && video.durationMs! <= 15000)) continue;
    final matches = captionHashtags(video.text)..addAll(captionKeywords(video.text));
    if (matches.intersection(topics).isNotEmpty) {
      topical.add(video);
    } else if (positiveAuthors.contains(video.userHandle.replaceFirst('@', '').toLowerCase())) {
      creator.add(video);
    }
  }
  return [...topical, ...creator];
}

/// Checks a UI transition by IDs only in memory. No ID is exported by the
/// event logger: callers record only a fixed success/failure event type.
bool dislikeAdvancedToAnotherVideo(
  List<Tweet> before,
  List<Tweet> after,
  String rejectedId,
  int originalIndex,
) {
  if (before.isEmpty || after.isEmpty || originalIndex < 0 ||
      originalIndex >= before.length ||
      before[originalIndex].id != rejectedId) return false;
  if (after.any((tweet) => tweet.id == rejectedId)) return false;
  final index = originalIndex.clamp(0, after.length - 1);
  return after[index].id != rejectedId;
}

/// Reorder new candidates only. Prefer authors not shown in the last ten
/// slots; if supply is narrow, retain playable videos rather than starve.
List<Tweet> diversifyAuthors(Iterable<Tweet> candidates, {
  Iterable<Tweet> previous = const <Tweet>[],
}) {
  String author(Tweet t) => t.userHandle.replaceFirst('@', '').toLowerCase();
  final remaining = candidates.toList();
  final result = <Tweet>[];
  final recent = previous.toList().reversed.take(10).toList().reversed
      .map(author).toList();
  while (remaining.isNotEmpty) {
    var best = 0;
    var bestPenalty = 100000;
    for (var i = 0; i < remaining.length; i++) {
      final a = author(remaining[i]);
      final count = recent.where((v) => v == a).length;
      final adjacent = recent.isNotEmpty && recent.last == a ? 10 : 0;
      // Prefer unused authors in the next window rather than merely
      // avoiding adjacent repeats when the candidate pool allows it.
      final penalty = count * 5 + adjacent;
      if (penalty < bestPenalty) {
        best = i;
        bestPenalty = penalty;
        if (penalty == 0) break;
      }
    }
    final chosen = remaining.removeAt(best);
    result.add(chosen);
    recent.add(author(chosen));
    if (recent.length > 10) recent.removeAt(0);
  }
  return result;
}
