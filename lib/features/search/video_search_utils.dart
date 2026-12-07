import '../../core/models/tweet.dart';
import '../player/verified_video_durations.dart';

String normalizeVideoSearch(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), ' ');

/// Preserve only unique playable MP4 videos longer than 15 seconds.
/// Unknown durations are candidates until the player verifies them.
List<Tweet> videoSearchResults(Iterable<Tweet> source) {
  final seen = <String>{};
  return [
    for (final tweet in source)
      if (tweet.isVideo && !verifiedVideoDurations.isShort(tweet.id) &&
          (tweet.durationMs == null || tweet.durationMs! > 15000) &&
          tweet.mediaUrls.any((url) =>
              Uri.tryParse(url)?.path.toLowerCase().endsWith('.mp4') == true) &&
          seen.add(tweet.id))
        tweet,
  ];
}


/// Do not relax explicit X operators, phrases, or account restrictions.
bool isPlainVideoSearch(String query) =>
    !RegExp(r'["():@#]|(?:^|\s)-|\b(?:OR|AND)\b').hasMatch(query);

const _searchStopWords = <String>{
  'le', 'la', 'les', 'un', 'une', 'des', 'de', 'du', 'et', 'en',
  'dans', 'sur', 'avec', 'pour', 'au', 'aux', 'the', 'a', 'an',
  'of', 'and', 'in', 'on', 'with', 'for', 'to',
};

List<String> significantVideoSearchWords(String query) {
  final words = normalizeVideoSearch(query).split(' ')
      .where((word) => word.isNotEmpty).toList();
  final meaningful = words.where((word) =>
      !_searchStopWords.contains(word.toLowerCase())).toList();
  return meaningful.length >= 2 ? meaningful : words;
}

/// Exact query first, then a bounded set of increasingly broad combinations.
/// No arbitrary unrelated terms and no single-word fallback for a long query.
List<String> videoSearchVariants(String input) {
  final exact = normalizeVideoSearch(input);
  if (exact.isEmpty) return [];
  final variants = <String>{exact};
  if (!isPlainVideoSearch(exact)) return variants.toList();
  final words = significantVideoSearchWords(exact);
  if (words.length < 3) return variants.toList();
  variants.add(words.join(' '));
  final ranked = [...words]..sort((a, b) => b.length.compareTo(a.length));
  final strong = ranked.take(3).toSet();
  variants.add(words.where(strong.contains).join(' '));
  variants.add(words.take(3).join(' '));
  variants.add(words.skip(words.length - 3).join(' '));
  final pair = ranked.take(2).toSet();
  variants.add(words.where(pair.contains).join(' '));
  final normalized = <String>{};
  return variants.where((v) => v.isNotEmpty && normalized.add(v.toLowerCase())).take(6).toList();
}

/// A cursor belongs to one source, query and sort. Empty filtered pages can
/// still have a valid next cursor. Repeated/cyclic cursors end this lane.
class VideoSearchLane {
  VideoSearchLane(this.query, {required this.publicSource, required this.top});
  final String query;
  final bool publicSource;
  final bool top;
  String? cursor;
  bool exhausted = false;
  final _seenCursors = <String>{};
  int _emptyPages = 0;

  /// Limit each lane even when the server keeps returning fresh cursors.
  bool recordPageProgress(int added) {
    _emptyPages = added == 0 ? _emptyPages + 1 : 0;
    if (_emptyPages < 3 || exhausted) return false;
    exhausted = true;
    return true;
  }

  void acceptCursor(String? next) {
    if (next == null || next.trim().isEmpty || !_seenCursors.add(next)) {
      exhausted = true;
      return;
    }
    cursor = next;
  }
}

List<VideoSearchLane> videoSearchPlan(String query, {required bool authenticated, required bool top}) {
  final variants = videoSearchVariants(query);
  return [
    for (final (index, variant) in variants.indexed) ...[
      if (authenticated) VideoSearchLane(variant, publicSource: false, top: top),
      if (authenticated && index == 0) VideoSearchLane(variant, publicSource: false, top: !top),
      VideoSearchLane(variant, publicSource: true, top: top),
    ],
  ];
}

/// Dedupe across every page and variant, including clips removed from the UI.
class VideoSearchSeen {
  final _ids = <String>{};
  final _keys = <String>{};
  final _paths = <String>{};
  List<Tweet> add(Iterable<Tweet> candidates) {
    final added = <Tweet>[];
    for (final video in videoSearchResults(candidates)) {
      final key = video.mediaKey;
      final paths = video.mediaUrls.map((url) => url.split(RegExp(r'[?#]')).first);
      if (_ids.contains(video.id) ||
          (key != null && key.isNotEmpty && _keys.contains(key)) ||
          paths.any(_paths.contains)) continue;
      _ids.add(video.id);
      if (key != null && key.isNotEmpty) _keys.add(key);
      _paths.addAll(paths);
      added.add(video);
    }
    return added;
  }
}

/// Cache search ranks exact matches ahead of relaxed matches; require at
/// least two meaningful words for a multi-word query, never unrelated clips.
int cachedVideoSearchScore(String text, String query) {
  final words = significantVideoSearchWords(query)
      .map((word) => word.toLowerCase()).toSet();
  final caption = text.toLowerCase();
  if (words.isEmpty) return 0;
  final matches = words.where(caption.contains).length;
  final minimum = words.length <= 2 ? words.length : (words.length * .6).ceil();
  return matches >= minimum ? matches : 0;
}
