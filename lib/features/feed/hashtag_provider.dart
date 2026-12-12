import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/client/account_provider.dart';
import '../../core/client/public_x_client.dart';
import '../../core/client/twitter_account.dart';
import '../../core/client/twitter_client.dart';
import '../../core/database/repository.dart';
import '../../core/models/tweet.dart';
import '../settings/settings_provider.dart';
import '../diagnostics/privacy_diagnostics.dart';
import 'feed_provider.dart';
import 'page_source.dart';
import 'local_video_reactions_provider.dart';

class HashtagListNotifier extends AsyncNotifier<List<String>> {
  @override
  FutureOr<List<String>> build() => Repository.getHashtags();

  Future<void> addHashtag(String tag) async {
    final cleanTag = tag.trim().startsWith('#') ? tag.trim() : '#${tag.trim()}';
    await Repository.addHashtag(cleanTag);
    ref.invalidateSelf();
  }

  Future<void> removeHashtag(String tag) async {
    await Repository.deleteHashtag(tag);
    ref.invalidateSelf();
  }
}

final hashtagListProvider =
    AsyncNotifierProvider<HashtagListNotifier, List<String>>(
  HashtagListNotifier.new,
);

String normalizeHashtagQuery(String hashtag) {
  final text = hashtag.trim();
  if (text.isEmpty) return '';
  return text.startsWith('#') ? text : '#$text';
}

/// A hashtag page works without X credentials: X -> public search ->
/// locally indexed videos. Failures stay visible instead of silently empty.
class HashtagMediaNotifier extends AsyncNotifier<FeedState> {
  HashtagMediaNotifier(this.arg);
  final String arg;
  final _invalidDurationIds = <String>{};

  void excludeInvalidDuration(String id) {
    _invalidDurationIds.add(id);
    final current = state.value;
    if (current != null) {
      state = AsyncData(current.copyWith(tweets: current.tweets.where((v) => v.id != id).toList()));
    }
  }
  String? _activeQuery;
  bool _usingPublic = false;
  String? _lastSourceError;

  Future<TweetResponse> _search({
    required String hashtag,
    String? cursor,
    int count = 20,
    bool more = false,
  }) async {
    final client = ref.read(twitterClientProvider);
    final authed =
        TwitterAccount.hasAuthSession(ref.read(accountProvider));
    final query = normalizeHashtagQuery(hashtag);
    if (query.isEmpty) return TweetResponse(tweets: []);
    final PageCursor page = (source: _usingPublic ? PageSource.public : PageSource.search,
        token: more ? cursor : null);
    Object? xError;
    if (authed && !_usingPublic) {
      try {
        final res = await client.fetchTrendingMedia(
          query: query,
          cursor: page.forSource(PageSource.search),
          count: count,
          sort: FeedSort.latest,
          filters: const {MediaFilter.video},
          timeoutSeconds: 10,
          reportErrors: true,
        ).timeout(const Duration(seconds: 13));
        if (res.tweets.isNotEmpty || res.cursorBottom?.isNotEmpty == true) {
          _activeQuery = query;
          return res;
        }
      } catch (error) {
        xError = error;
      }
    }
    try {
      final public = await PublicXClient()
          .searchVideos(query, count: count, cursor: page.forSource(PageSource.public))
          .timeout(const Duration(seconds: 15));
      _usingPublic = true;
      _activeQuery = query;
      if (public.tweets.isNotEmpty || more || public.cursorBottom?.isNotEmpty == true) return public;
    } catch (error) {
      if (more) rethrow;
      _lastSourceError = 'X : ${xError ?? 'aucun résultat'} ; public : $error';
    }
    return TweetResponse(tweets: []);
  }

  Future<TweetResponse> _collect(String hashtag, int count,
      {String? cursor, Set<String>? existing}) async {
    final ids = existing ?? <String>{};
    final visited = <PageCursor>{};
    final added = <Tweet>[];
    for (var attempt = 0; attempt < 3; attempt++) {
      visited.add((source: _usingPublic ? PageSource.public : PageSource.search, token: cursor));
      final response = await _search(hashtag: hashtag, count: count,
          cursor: cursor, more: cursor != null);
      if (!ref.mounted) return TweetResponse(tweets: []);
      final reactions = ref.read(localVideoReactionsProvider).value;
      added.addAll(FeedState(tweets: response.tweets).tweets.where((t) =>
          !_invalidDurationIds.contains(t.id) && reactions?[t.id]?.value != -1 &&
          ids.add(t.id)));
      final PageCursor next = (source: _usingPublic ? PageSource.public : PageSource.search,
          token: response.cursorBottom);
      cursor = next.hasMore && !visited.contains(next) ? next.token : null;
      if (cursor == null || added.isNotEmpty) break;
    }
    return TweetResponse(tweets: added, cursorBottom: cursor);
  }

  @override
  Future<FeedState> build() async {
    final settings = ref.watch(settingsProvider);
    // Reset on a new request, but remember which backend supplied the cursor
    // so that pagination never passes an X cursor to the public API.
    _usingPublic = false;
    _lastSourceError = null;
    final hashtag = normalizeHashtagQuery(arg);
    if (hashtag.isEmpty) {
      return FeedState(tweets: []);
    }
    final response = await _collect(hashtag, settings.timelineBatchSize);
    if (!ref.mounted) return FeedState(tweets: []);
    var tweets = response.tweets;
    if (tweets.isEmpty) {
      tweets = await Repository.getHashtagCachedMedia(
          hashtag, settings.timelineBatchSize * 3,
          filters: const {MediaFilter.video});
    } else {
      unawaited(Repository.insertCachedMedia(tweets));
    }
    tweets = FeedState(tweets: tweets).tweets.where((t) => !_invalidDurationIds.contains(t.id)).toList();
    // If X and public search are unavailable, the local cache remains
    // searchable. An empty cache gives an explicit error, not a broken page.
    if (tweets.isEmpty && _lastSourceError != null) {
      PrivacyDiagnostics.instance.record(DiagnosticEvent.hashtagFailed);
      throw StateError(
        'Impossible de charger #${hashtag.replaceFirst('#', '')}. '
        '${_lastSourceError!}',
      );
    }
    PrivacyDiagnostics.instance.record(
        tweets.isEmpty ? DiagnosticEvent.hashtagEmpty
            : DiagnosticEvent.hashtagLoaded,
        resultCount: tweets.length);
    return FeedState(
      tweets: tweets,
      cursorBottom: response.cursorBottom,
    );
  }

  Future<void> refresh() async {
    _usingPublic = false;
    ref.invalidateSelf();
  }

  Future<void> fetchMore() async {
    final current = state.value;
    if (current == null || current.isLoadingMore ||
        current.cursorBottom == null || current.cursorBottom!.isEmpty) return;
    state = AsyncData(current.copyWith(isLoadingMore: true));
    try {
      final response = await _collect(_activeQuery ?? arg,
          ref.read(settingsProvider).loadBatchSize, cursor: current.cursorBottom,
          existing: current.tweets.map((t) => t.id).toSet());
      if (!ref.mounted) return;
      final latest = state.value ?? current;
      final seen = latest.tweets.map((t) => t.id).toSet();
      final added = FeedState(tweets: response.tweets).tweets.where((t) => seen.add(t.id) && !_invalidDurationIds.contains(t.id)).toList();
      if (added.isNotEmpty) unawaited(Repository.insertCachedMedia(added));
      state = AsyncData(latest.copyWith(
        tweets: [...latest.tweets, ...added],
        // Never repeatedly re-fetch an exhausted cursor.
        cursorBottom: response.cursorBottom, replaceCursor: true,
        isLoadingMore: false,
      ));
    } catch (_) {
      if (ref.mounted) {
        state = AsyncData((state.value ?? current).copyWith(isLoadingMore: false));
      }
    }
  }
}

final hashtagMediaProvider =
    AsyncNotifierProvider.family<HashtagMediaNotifier, FeedState, String>(
  HashtagMediaNotifier.new,
);
