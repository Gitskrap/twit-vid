import '../../core/models/local_video_reaction.dart';
import '../../core/models/tweet.dart';
import 'similar_video_discovery.dart';

/// Lightweight, on-device recommendation signals from captions/hashtags.
/// No personal like/dislike data is sent to X or to a recommendation server.
const _stopWords = <String>{
  'video', 'videos', 'vidéo', 'vidéos', 'watch', 'follow', 'subscribe',
  'twitter', 'https', 'http', 'today', 'demain', 'avec', 'pour', 'dans',
  'vous', 'nous', 'tous', 'tout', 'cette', 'comme', 'plus', 'moins',
  'from', 'this', 'that', 'with', 'have', 'your', 'just', 'next',
  'what', 'when', 'where', 'pourquoi', 'merci', 'bonjour', 'because',
  'here', 'there', 'part', 'dont', 'about', 'the', 'and', 'regarde',
  'regardez', 'voir', 'bien', 'bonne', 'great', 'fresh', 'original',
  'posting', 'viral', 'latest', 'youtu', 'com',
};

/// Literal tags and ranking terms must use different rules. Do not truncate
/// a 31-character tag to a different tag that happens to share a prefix.
Set<String> literalHashtags(String caption) => RegExp(r'#[\wÀ-ÿ]+')
    .allMatches(caption)
    .map((m) => m.group(0)!.substring(1).toLowerCase())
    .where((tag) => tag.length >= 2 && tag.length <= 40)
    .toSet();

Set<String> captionHashtags(String caption) =>
    literalHashtags(caption)..removeWhere(_stopWords.contains);

Set<String> captionKeywords(String caption) {
  final cleaned = caption
      .replaceAll(RegExp(r'https?://\S+'), ' ')
      .replaceAll(RegExp(r'@[A-Za-z0-9_]+|#[\wÀ-ÿ]+'), ' ');
  return RegExp(r'[A-Za-zÀ-ÿ]{4,30}')
      .allMatches(cleaned)
      .map((match) => match.group(0)!.toLowerCase())
      .where((word) => !_stopWords.contains(word))
      .toSet();
}

/// Only an explicit rejection or a literal blocked tag permanently excludes
/// the clip. Similarity changes ranking, never the active queue prefix.
bool excludedByFeedback(Tweet candidate, Map<String, LocalVideoReaction> reactions, {
  Iterable<String> blockedHashtags = const <String>[],
}) {
  if (reactions[candidate.id]?.value == -1) return true;
  if (blockedHashtags.isEmpty) return false;
  final tags = literalHashtags(candidate.text);
  return blockedHashtags.any((t) =>
      tags.contains(t.trim().replaceFirst(RegExp(r'^#+'), '').toLowerCase()));
}

/// Build once per batch, not once per candidate. Existing SQLite rows already
/// carry updated_at. One refusal costs 2 points for 7 days, then 1 until day 30.
Map<String, int> recentPenalties(Iterable<LocalVideoReaction> feedback,
    {DateTime? now}) {
  final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final penalties = <String, int>{};
  for (final item in feedback) {
    if (item.value != -1) continue;
    final days = Duration(milliseconds: at - (item.updatedAtMs ?? at)).inDays;
    if (days >= 30) continue;
    final terms = captionHashtags(item.caption)..addAll(captionKeywords(item.caption));
    for (final term in terms) {
      penalties[term] = (penalties[term] ?? 0) + (days < 7 ? 2 : 1);
    }
  }
  return penalties;
}

List<Tweet> rankByFeedback(Iterable<Tweet> source, Map<String, LocalVideoReaction> reactions) {
  final costs = recentPenalties(reactions.values);
  if (costs.isEmpty) return source.toList();
  int cost(Tweet video) {
    if (reactions[video.id]?.value == 1) return 0;
    final words = captionHashtags(video.text)..addAll(captionKeywords(video.text));
    return words.fold<int>(0, (total, word) => total + (costs[word] ?? 0));
  }
  final scored = [for (final (i, video) in source.indexed) (cost(video), i, video)];
  scored.sort((a,b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1));
  return scored.map((entry) => entry.$3).toList();
}

List<Tweet> filterByFeedback(
  Iterable<Tweet> videos,
  Map<String, LocalVideoReaction> reactions, {
  Iterable<String> blockedHashtags = const <String>[],
}) =>
    videos.where((video) => !excludedByFeedback(
        video, reactions, blockedHashtags: blockedHashtags)).toList();

/// Local liked videos become stronger genre signals than passive follows.
/// A negative signal is never used to generate a search query.
List<String> personalizedVideoTopics(
  Iterable<Tweet> savedSubscriptionVideos,
  Map<String, LocalVideoReaction> reactions, {
  int limit = 3,
  Iterable<String> followedHashtags = const <String>[],
  Iterable<Tweet> watchedVideos = const <Tweet>[],
  Iterable<String> blockedHashtags = const <String>[],
}) {
  final scores = <String, int>{};
  for (final topic in topicsFromSubscribedVideos(savedSubscriptionVideos,
      limit: 8)) {
    scores[topic] = (scores[topic] ?? 0) + 2;
  }

  // Videos actually watched for several seconds are evidence of interest,
  // not just an incidental swipe. They are softer signals than explicit likes.
  final authorWatchCounts = <String, int>{};
  for (final video in watchedVideos) {
    if (!video.isVideo || video.text.trim().isEmpty || reactions[video.id]?.value == -1) continue;
    final author = video.userHandle.replaceFirst('@', '').toLowerCase();
    final count = authorWatchCounts[author] ?? 0;
    if (count >= 3) continue;
    authorWatchCounts[author] = count + 1;
    final duration = video.durationMs ?? 0;
    final watched = video.watchedSeconds;
    final ratio = duration > 0 && watched != null ? watched * 1000 / duration : 0.5;
    final weight = ratio >= .8 ? 7 : ratio >= .4 ? 4 : 2;
    for (final tag in captionHashtags(video.text)) {
      scores[tag] = (scores[tag] ?? 0) + weight;
    }
    for (final word in captionKeywords(video.text)) {
      scores[word] = (scores[word] ?? 0) + (weight >= 7 ? 2 : 1);
    }
  }

  // Explicitly followed hashtags are stronger than passive subscriptions.
  // Explicit follows keep a positive floor even after several rejections.
  final distinctTags = <String>{};
  for (final hashtag in followedHashtags) {
    final topic = hashtag.trim().replaceFirst(RegExp(r'^#+'), '').toLowerCase();
    if (RegExp(r'^[\wÀ-ÿ]{2,40}$').hasMatch(topic) &&
        !_stopWords.contains(topic) && distinctTags.add(topic)) {
      scores[topic] = (scores[topic] ?? 0) + 6;
    }
  }

  final penalties = recentPenalties(reactions.values);
  for (final feedback in reactions.values) {
    if (feedback.value != 1) continue;
    for (final tag in captionHashtags(feedback.caption)) {
      scores[tag] = (scores[tag] ?? 0) + 8;
    }
    for (final word in captionKeywords(feedback.caption)) {
      scores[word] = (scores[word] ?? 0) + 3;
    }
  }
  // User blacklist always wins over subscriptions, likes, watches and tags.
  // It also prevents searching X for blacklisted topics.
  final blocked = blockedHashtags
      .map((tag) => tag.trim().replaceFirst(RegExp(r'^#+'), '').toLowerCase())
      .toSet();
  scores.updateAll((topic, score) {
    final adjusted = score - (penalties[topic] ?? 0);
    return distinctTags.contains(topic) && adjusted < 1 ? 1 : adjusted;
  });
  scores.removeWhere((topic, score) => blocked.contains(topic) || score <= 0);
  final ranked = scores.entries.toList()
    ..sort((a, b) {
      final byScore = b.value.compareTo(a.value);
      return byScore == 0 ? a.key.compareTo(b.key) : byScore;
    });
  return ranked.take(limit).map((entry) => entry.key).toList();
}
