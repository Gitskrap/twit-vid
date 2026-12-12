import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/client/twitter_client.dart';
import '../../core/client/twitter_account.dart';
import '../../core/client/account_provider.dart';
import '../../core/client/public_x_client.dart';
import '../../core/database/repository.dart';
import '../../core/database/entities.dart';
import '../feed/feed_provider.dart'; // For FeedState
import '../settings/settings_provider.dart';
import '../feed/page_source.dart';
import '../feed/local_video_reactions_provider.dart';
import '../../core/models/tweet.dart';

final userProfileProvider =
    FutureProvider.family<Subscription?, String>((ref, screenName) async {
  final account = ref.watch(accountProvider);
  final handle = screenName.startsWith('@')
      ? screenName.substring(1)
      : screenName;
  // Use local bookmark metadata when logged out or remote access is denied.
  // The saved list works independently of an X login.
  if (account != null) {
    try {
      final profile = await ref.watch(twitterClientProvider).fetchProfile(handle);
      if (profile != null) return profile;
    } catch (error) {
      debugPrint('Profile lookup unavailable: $error');
    }
  }
  final local = await Repository.getSubscriptions();
  Subscription? saved;
  for (final sub in local) {
    if (sub.screenName.toLowerCase() == handle.toLowerCase()) {
      saved = sub;
      break;
    }
  }
  if (account == null &&
      (saved == null || saved.profileImageUrl == null)) {
    final publicProfile = await PublicXClient().profile(handle);
    if (publicProfile != null) return publicProfile;
  }
  return saved;
});

class UserMediaNotifier extends AsyncNotifier<FeedState> {
  UserMediaNotifier(this.arg);
  final String arg;
  final _invalidDurationIds = <String>{};

  PageSource _source = PageSource.timeline;
  int _epoch = 0;

  bool _eligible(Tweet t) => !_invalidDurationIds.contains(t.id) &&
      ref.read(localVideoReactionsProvider).value?[t.id]?.value != -1;

  void excludeInvalidDuration(String id) {
    _invalidDurationIds.add(id);
    removeVideo(id);
  }

  void removeVideo(String id) {
    final current = state.value;
    if (current != null) {
      state = AsyncData(current.copyWith(tweets: current.tweets.where((v) => v.id != id).toList()));
    }
  }

  @override
  FutureOr<FeedState> build() async {
    final client = ref.watch(twitterClientProvider);
    ref.watch(settingsProvider.select((s) => (s.loadBatchSize, s.cooldownDuration)));
    final settings = ref.read(settingsProvider);
    ref.watch(accountProvider);
    final epoch = ++_epoch;
    await ref.read(localVideoReactionsProvider.future);
    if (!ref.mounted || epoch != _epoch) return FeedState(tweets: []);
    final screenName = arg.startsWith('@') ? arg.substring(1) : arg;

    // 1. Try to load from cache immediately to show SOMETHING
    final cached =
        await Repository.getUserCachedMedia(screenName, settings.loadBatchSize);

    // Use the public read-only media source when logged out. A provider
    // outage cannot erase already cached videos.
    if (!ref.mounted || epoch != _epoch) return FeedState(tweets: []);
    unawaited(_fetchFreshData(screenName, client, settings));

    return FeedState(
      tweets: cached.where(_eligible).map((t) => t.copyWith(source: 'Cache')).toList(),
      isRefreshing: true,
    );
  }

  Future<void> refresh() async {
    final screenName = arg.startsWith('@') ? arg.substring(1) : arg;
    final currentState = state.value;
    if (currentState != null) {
      state = AsyncData(currentState.copyWith(isRefreshing: true, isLoadingMore: false));
    }
    final client = ref.read(twitterClientProvider);
    final settings = ref.read(settingsProvider);
    await _fetchFreshData(screenName, client, settings);
  }

  Future<void> _fetchFreshData(
    String screenName,
    TwitterClient client,
    SettingsState settings,
  ) async {
    final epoch = ++_epoch;
    try {
      final result = await _pages(client, screenName, settings, epoch);
      if (!ref.mounted || epoch != _epoch) return;
      final current = state.value ?? FeedState(tweets: []);
      final ids = current.tweets.map((t) => t.id).toSet();
      final merged = [...current.tweets.where(_eligible),
        ...result.items.where((t) => _eligible(t) && ids.add(t.id))];
      merged.sort((a, b) => (b.createdAt ?? DateTime(0))
          .compareTo(a.createdAt ?? DateTime(0)));
      _source = result.next.source;
      state = AsyncData(FeedState(tweets: merged, cursorBottom: result.next.token));
    } catch (e, st) {
      debugPrint('XFLOW: Background user media fetch error: $e');
      if (!ref.mounted || epoch != _epoch) return;
      if (state.hasValue && state.value!.tweets.isEmpty) {
        state = AsyncError(e, st);
      } else if (state.hasValue) {
        state = AsyncData(state.value!.copyWith(isRefreshing: false));
      }
    }
  }

  Future<void> fetchMore() async {
    final currentState = state.value;
    final screenName = arg.startsWith('@') ? arg.substring(1) : arg;

    if (currentState == null || currentState.isRefreshing || currentState.isLoadingMore || currentState.cursorBottom == null || currentState.cursorBottom!.isEmpty) {
      return;
    }

    final client = ref.read(twitterClientProvider);
    final settings = ref.read(settingsProvider);
    state = AsyncData(currentState.copyWith(isLoadingMore: true));

    final epoch = _epoch;
    try {
      final result = await _pages(client, screenName, settings, epoch,
          after: (source: _source, token: currentState.cursorBottom),
          existing: currentState.tweets.map((t) => t.id).toSet());
      if (!ref.mounted || epoch != _epoch) return;
      final latest = state.value ?? currentState;
      _source = result.next.source;
      state = AsyncData(latest.copyWith(
        tweets: [...latest.tweets.where(_eligible), ...result.items.where(_eligible)],
        cursorBottom: result.next.token,
        replaceCursor: true,
        isLoadingMore: false,
      ));
    } catch (_) {
      if (!ref.mounted || epoch != _epoch) return;
      state = AsyncData((state.value ?? currentState).copyWith(isLoadingMore: false));
    }
  }

  Future<({List<Tweet> items, PageCursor next})> _pages(
      TwitterClient client, String handle, SettingsState settings, int epoch,
      {PageCursor? after, Set<String>? existing}) async {
    final ids = existing ?? <String>{};
    final visited = <PageCursor>{};
    var page = after ?? (source: PageSource.timeline, token: null);
    final items = <Tweet>[];
    for (var attempt = 0; attempt < 3; attempt++) {
      visited.add(page);
      final result = await _fetchUserMedia(client, handle, page: page,
          cooldownMinutes: settings.cooldownDuration);
      if (!ref.mounted || epoch != _epoch) break;
      page = (source: result.source, token: result.response.cursorBottom);
      if (visited.contains(page)) page = (source: page.source, token: null);
      final videos = FeedState(tweets: result.response.tweets).tweets;
      items.addAll(videos.where((t) => _eligible(t) && ids.add(t.id))
          .map((t) => t.copyWith(source: 'API')));
      if (items.isNotEmpty || !page.hasMore) break;
    }
    if (items.isNotEmpty) await Repository.insertCachedMedia(items);
    return (items: items, next: page);
  }

  Future<({PageSource source, TweetResponse response})> _fetchUserMedia(
    TwitterClient client,
    String screenName, {
    required PageCursor page,
    required int cooldownMinutes,
  }) async {
    // The authenticated user timeline can silently return zero tweets when
    // an X GraphQL operation ID has expired. Try the search timeline and a
    // public read-only source before showing an empty profile.
    if (page.source != PageSource.public &&
        TwitterAccount.hasAuthSession(ref.read(accountProvider))) {
      if (page.source == PageSource.timeline) {
        Subscription? profile;
        try {
          profile = await client.fetchProfile(screenName);
        } catch (e) {
          debugPrint('XFLOW: Could not resolve @$screenName profile id: $e');
        }

        final userId = profile?.id;
        if (userId != null && userId.isNotEmpty) {
          try {
            final timeline = await client.fetchUserTimeline(
              userId,
              cursor: page.forSource(PageSource.timeline),
              cooldownMinutes: cooldownMinutes,
            );
            if (timeline.tweets.isNotEmpty || timeline.cursorBottom?.isNotEmpty == true) {
              return (source: PageSource.timeline, response: timeline);
            }
          } catch (e) {
            debugPrint('XFLOW: User timeline fetch failed: $e');
          }
        }

      }
      try {
        final searched = await client.fetchUserTimelineByScreenName(
          screenName,
          cursor: page.forSource(PageSource.search),
          cooldownMinutes: cooldownMinutes,
        );
        if (searched.tweets.isNotEmpty || searched.cursorBottom?.isNotEmpty == true) {
          return (source: PageSource.search, response: searched);
        }
      } catch (e) {
        debugPrint('XFLOW: X profile search fallback failed: $e');
      }
    }
    // FxEmbed is for public posts only: it must not be given X cookies.
    try {
      return (source: PageSource.public, response: await PublicXClient()
          .userVideos(screenName, cursor: page.forSource(PageSource.public)));
    } catch (e) {
      debugPrint('XFLOW: Public video fallback failed: $e');
      rethrow;
    }
  }
}

final userMediaNotifierProvider =
    AsyncNotifierProvider.family<UserMediaNotifier, FeedState, String>(
        UserMediaNotifier.new);
