import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xflow/core/models/local_video_reaction.dart';
import 'package:xflow/core/models/tweet.dart';
import 'package:xflow/features/cast/cast_video_button.dart';
import 'package:xflow/features/feed/liked_videos_screen.dart';
import 'package:xflow/features/feed/local_video_reactions_provider.dart';
import 'package:xflow/features/player/player_pool_provider.dart';
import 'package:xflow/features/player/widgets/media_container.dart';
import 'package:xflow/features/settings/settings_provider.dart';
import 'package:xflow/features/subscriptions/subscription_list_screen.dart';

void main() {
  testWidgets(
    'last liked video playback failure returns to the liked grid',
    (tester) async {
      final tweets = [
        Tweet(
          id: '1000000000000000001',
          text: 'First liked video',
          userHandle: '@first',
          mediaUrls: const ['https://example.com/first.mp4'],
          isVideo: true,
        ),
        Tweet(
          id: '1000000000000000002',
          text: 'Last liked video',
          userHandle: '@last',
          mediaUrls: const ['https://example.com/last.mp4'],
          isVideo: true,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            likedVideosProvider.overrideWith((ref) async => tweets),
            localVideoReactionsProvider.overrideWith(
              () => FakeLikedReactions(tweets),
            ),
            playerPoolProvider.overrideWith(() => EmptyPlayerPool()),
            activeCastTweetProvider.overrideWith(() => InactiveCast()),
            settingsProvider.overrideWith(() => TestSettings()),
            subscriptionListProvider.overrideWith(
              () => EmptySubscriptions(),
            ),
          ],
          child: const MaterialApp(home: LikedVideosScreen()),
        ),
      );
      await pumpFrames(tester);

      expect(find.byKey(ValueKey(tweets[0].id)), findsOneWidget);
      expect(find.byKey(ValueKey(tweets[1].id)), findsOneWidget);

      await tester.tap(find.byKey(ValueKey(tweets[0].id)));
      await pumpFrames(tester);

      var container = visibleContainer(tester);
      expect(container.tweet.id, tweets[0].id);

      container.onPlaybackError!();
      await pumpFrames(tester);

      container = visibleContainer(tester);
      expect(container.tweet.id, tweets[1].id,
          reason: 'The first failure must advance to the second liked video.');

      container.onPlaybackError!();
      await tester.pump();
      await pumpUntilPlayerClosed(tester);

      expect(
        find.byType(TiktokMediaContainer),
        findsNothing,
        reason: 'The last failure must leave the player and return to the grid.',
      );
      expect(find.byKey(ValueKey(tweets[0].id)), findsOneWidget);
      expect(find.byKey(ValueKey(tweets[1].id)), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

TiktokMediaContainer visibleContainer(WidgetTester tester) {
  final containers = tester.widgetList<TiktokMediaContainer>(
    find.byType(TiktokMediaContainer),
  ).where((container) => container.isVisible).toList();
  expect(containers, hasLength(1));
  return containers.single;
}

Future<void> pumpUntilPlayerClosed(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    if (find.byType(TiktokMediaContainer).evaluate().isEmpty) return;
    await tester.pump(const Duration(milliseconds: 100));
  }
  fail('The liked player did not close within 4 seconds.');
}

Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class FakeLikedReactions extends LocalVideoReactionsNotifier {
  FakeLikedReactions(this.tweets);

  final List<Tweet> tweets;

  @override
  FutureOr<Map<String, LocalVideoReaction>> build() => {
        for (final tweet in tweets)
          tweet.id: LocalVideoReaction(
            videoId: tweet.id,
            value: 1,
            caption: tweet.text,
            author: tweet.userHandle,
          ),
      };
}

class EmptyPlayerPool extends PlayerPoolNotifier {
  @override
  Map<String, PlayerInstance> build() => {};

  @override
  void warmup(
    String id,
    String url, {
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

  @override
  Future<void> stop() async {}
}

class TestSettings extends SettingsNotifier {
  @override
  SettingsState build() => SettingsState(isInitialized: true);
}

class EmptySubscriptions extends SubscriptionListNotifier {
  @override
  SubscriptionListState build() => SubscriptionListState(isLoading: false);
}
