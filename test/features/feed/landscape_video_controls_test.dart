import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xflow/core/models/local_video_reaction.dart';
import 'package:xflow/core/models/tweet.dart';
import 'package:xflow/features/feed/local_video_reactions_provider.dart';
import 'package:xflow/features/feed/widgets/tweet_text_overlay.dart';
import 'package:xflow/features/subscriptions/subscription_list_screen.dart';

class FakeReactions extends LocalVideoReactionsNotifier {
  int taps = 0;
  @override
  FutureOr<Map<String, LocalVideoReaction>> build() => {};
  @override
  Future<void> toggle(Tweet tweet, int reaction) async {
    taps++;
    final old = state.value?[tweet.id]?.value;
    state = AsyncData(old == reaction ? {} : {
      tweet.id: LocalVideoReaction(videoId: tweet.id, value: reaction,
        caption: tweet.text, author: tweet.userHandle),
    });
  }
}
class FakeSubscriptions extends SubscriptionListNotifier {
  @override
  SubscriptionListState build() => SubscriptionListState(isLoading: false);
}

void main() {
  testWidgets('landscape hides caption and author, heart remains hit-testable across rotations', (tester) async {
    final reactions = FakeReactions();
    final container = ProviderContainer(overrides: [
      localVideoReactionsProvider.overrideWith(() => reactions),
      subscriptionListProvider.overrideWith(FakeSubscriptions.new),
    ]);
    addTearDown(container.dispose);
    final tweet = Tweet(id: 'test', text: 'Example caption', userHandle: '@creator',
      mediaUrls: const ['https://example.com/v.mp4'], isVideo: true);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 360);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(UncontrolledProviderScope(container: container,
      child: MaterialApp(home: Scaffold(body: TweetTextOverlay(tweet: tweet))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Example caption', findRichText: true), findsNothing);
    expect(find.text('@creator'), findsNothing);
    expect(find.byTooltip('J’aime').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('J’aime'));
    await tester.pumpAndSettle();
    expect(reactions.taps, 1);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.byTooltip('Retirer mon J’aime').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Retirer mon J’aime'));
    await tester.pumpAndSettle();
    expect(reactions.taps, 2);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpAndSettle();
    expect(find.text('@creator'), findsOneWidget);
    expect(find.text('Example caption', findRichText: true), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border).hitTestable(), findsOneWidget);
    await tester.tap(find.byIcon(Icons.favorite_border));
    await tester.pumpAndSettle();
    expect(reactions.taps, 3);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
