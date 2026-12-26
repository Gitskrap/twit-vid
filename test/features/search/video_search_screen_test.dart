import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:xflow/core/client/account_provider.dart';
import 'package:xflow/core/client/twitter_client.dart';
import 'package:xflow/core/models/local_video_reaction.dart';
import 'package:xflow/core/models/tweet.dart';
import 'package:xflow/features/cast/cast_video_button.dart';
import 'package:xflow/features/feed/feed_provider.dart';
import 'package:xflow/features/feed/local_video_reactions_provider.dart';
import 'package:xflow/features/player/player_pool_provider.dart';
import 'package:xflow/features/search/video_search_screen.dart';
import 'package:xflow/features/settings/settings_provider.dart';
import 'package:xflow/features/subscriptions/subscription_list_screen.dart';

import '../../fake_account.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  testWidgets(
    'filtered pages with fresh cursors continue to valid results',
    (tester) async {
      final client = FakeSearchClient();
      final rejected = testVideo('filtered', durationMs: 5000);
      client.stub(cursor: null, response: TweetResponse(
        tweets: [rejected], cursorBottom: 'cursor-1',
      ));
      client.stub(cursor: 'cursor-1', response: TweetResponse(
        tweets: [rejected], cursorBottom: 'cursor-2',
      ));
      client.stub(cursor: 'cursor-2', response: TweetResponse(
        tweets: List.generate(9, (index) => testVideo('valid-$index')),
        cursorBottom: null,
      ));

      final container = ProviderContainer(overrides: [
        accountProvider.overrideWith(FakeSignedIn.new),
        twitterClientProvider.overrideWithValue(client),
        playerPoolProvider.overrideWith(EmptyPlayerPool.new),
        activeCastTweetProvider.overrideWith(InactiveCast.new),
        castPlaylistProvider.overrideWith(EmptyCastPlaylist.new),
        localVideoReactionsProvider.overrideWith(EmptyReactions.new),
        settingsProvider.overrideWith(TestSettings.new),
        subscriptionListProvider.overrideWith(EmptySubscriptions.new),
      ]);
      addTearDown(container.dispose);

      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: VideoSearchScreen()),
      ));
      await tester.enterText(find.byType(TextField), 'plain');
      await tester.tap(find.byTooltip('Lancer la recherche'));
      await pumpUntil(testing: tester, condition: () => client.cursors.length == 3);

      expect(client.cursors, [null, 'cursor-1', 'cursor-2']);
      expect(find.byKey(const ValueKey('valid-0')), findsWidgets);
      expect(find.text('1 / 9'), findsOneWidget);
      expect(find.byKey(const ValueKey('filtered')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'advancing near the reserve requests the next cursor',
    (tester) async {
      final client = FakeSearchClient();
      client.stub(cursor: null, response: TweetResponse(
        tweets: List.generate(9, (index) => testVideo('first-$index')),
        cursorBottom: 'next-page',
      ));
      client.stub(cursor: 'next-page', response: TweetResponse(
        tweets: [testVideo('second-page')], cursorBottom: null,
      ));

      final container = ProviderContainer(overrides: [
        accountProvider.overrideWith(FakeSignedIn.new),
        twitterClientProvider.overrideWithValue(client),
        playerPoolProvider.overrideWith(EmptyPlayerPool.new),
        activeCastTweetProvider.overrideWith(InactiveCast.new),
        castPlaylistProvider.overrideWith(EmptyCastPlaylist.new),
        localVideoReactionsProvider.overrideWith(EmptyReactions.new),
        settingsProvider.overrideWith(TestSettings.new),
        subscriptionListProvider.overrideWith(EmptySubscriptions.new),
      ]);
      addTearDown(container.dispose);

      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: VideoSearchScreen()),
      ));
      await tester.enterText(find.byType(TextField), 'plain');
      await tester.tap(find.byTooltip('Lancer la recherche'));
      await pumpUntil(testing: tester, condition: () => client.cursors.length == 1);
      expect(find.text('1 / 9'), findsOneWidget);

      final pageView = tester.widget<PageView>(find.byType(PageView));
      pageView.controller!.jumpToPage(1);
      await pumpUntil(
        testing: tester,
        condition: () => find.text('2 / 10').evaluate().isNotEmpty,
      );

      expect(client.cursors.take(2), [null, 'next-page']);
      expect(find.text('2 / 10'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> pumpUntil({
  required WidgetTester testing,
  required bool Function() condition,
}) async {
  for (var index = 0; index < 40; index++) {
    if (condition()) {
      await testing.pump();
      return;
    }
    await testing.pump(const Duration(milliseconds: 50));
  }
  fail('Search did not request the expected sequence of cursors.');
}

Tweet testVideo(String id, {int durationMs = 20000}) => Tweet(
  id: id,
  text: 'Synthetic test video',
  userHandle: '@test',
  mediaUrls: ['https://example.com/$id.mp4'],
  isVideo: true,
  durationMs: durationMs,
);

class FakeSearchClient extends TwitterClient {
  final responses = <String?, TweetResponse>{};
  final cursors = <String?>[];

  void stub({required String? cursor, required TweetResponse response}) {
    responses[cursor] = response;
  }

  @override
  Future<TweetResponse> fetchTrendingMedia({
    String? cursor,
    String? query,
    FeedSort? sort,
    Set<MediaFilter>? filters,
    int count = 20,
    int cooldownMinutes = 15,
    int? minFaves,
    int timeoutSeconds = 15,
    bool reportErrors = false,
    bool interactive = false,
  }) async {
    cursors.add(cursor);
    return responses[cursor] ?? (throw StateError('Unexpected cursor: $cursor'));
  }
}

class EmptyPlayerPool extends PlayerPoolNotifier {
  @override
  Map<String, PlayerInstance> build() => {};

  @override
  void warmup(String id, String url, {
    bool isLandscape = false,
    void Function(String)? onShortVideo,
  }) {}

  @override
  void cleanupExcept(Set<String> activeIds) {}
}

class InactiveCast extends ActiveCastTweetNotifier {
  @override
  String? build() => null;

  @override
  void selectFromPhone(Tweet tweet, List<Tweet> queue) {}
}

class EmptyCastPlaylist extends CastPlaylistNotifier {
  @override
  List<Tweet> build() => const [];
}

class EmptyReactions extends LocalVideoReactionsNotifier {
  @override
  FutureOr<Map<String, LocalVideoReaction>> build() => {};
}

class TestSettings extends SettingsNotifier {
  @override
  SettingsState build() => SettingsState(isInitialized: true, autoplay: false);
}

class EmptySubscriptions extends SubscriptionListNotifier {
  @override
  SubscriptionListState build() => SubscriptionListState(isLoading: false);
}
