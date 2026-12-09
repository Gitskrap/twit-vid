import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xflow/features/player/widgets/video_reaction_swipe.dart';

void main() {
  const feedback = ValueKey('swipe-feedback');

  Widget player(List<VideoSwipeReaction> reactions, {bool enabled = true, Widget? child}) =>
      MaterialApp(home: Scaffold(body: VideoReactionSwipe(
        enabled: enabled, onReaction: reactions.add,
        child: child ?? const SizedBox.expand(),
      )));

  Future<void> swipe(WidgetTester tester, Offset offset) async {
    await tester.timedDrag(find.byType(VideoReactionSwipe), offset,
        const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  testWidgets('horizontal gestures react once; vertical and small gestures do not', (tester) async {
    final reactions = <VideoSwipeReaction>[];
    await tester.pumpWidget(player(reactions));
    await swipe(tester, const Offset(160, 0));
    await swipe(tester, const Offset(-160, 0));
    await swipe(tester, const Offset(0, -180));
    await swipe(tester, const Offset(25, 0));
    expect(reactions, [VideoSwipeReaction.like, VideoSwipeReaction.dislike]);
    expect(find.byKey(feedback), findsNothing);
  });

  testWidgets('card follows finger, confirms only after exit and returns if page remains', (tester) async {
    final reactions = <VideoSwipeReaction>[];
    await tester.pumpWidget(player(reactions));
    final gesture = await tester.startGesture(tester.getCenter(find.byType(VideoReactionSwipe)));
    await gesture.moveBy(const Offset(140, 0));
    await tester.pump();
    expect(find.byKey(feedback), findsOneWidget);
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    expect(reactions, isEmpty);
    await gesture.up();
    await tester.pump();
    expect(reactions, isEmpty);
    await tester.pump(const Duration(milliseconds: 90));
    expect(reactions, isEmpty);
    await tester.pumpAndSettle();
    expect(reactions, [VideoSwipeReaction.like]);
    expect(find.byKey(feedback), findsNothing);
  });

  testWidgets('short swipe springs back with no reaction', (tester) async {
    final reactions = <VideoSwipeReaction>[];
    await tester.pumpWidget(player(reactions));
    final gesture = await tester.startGesture(tester.getCenter(find.byType(VideoReactionSwipe)));
    await gesture.moveBy(const Offset(-45, 0));
    await tester.pump();
    expect(find.byIcon(Icons.thumb_down_rounded), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(reactions, isEmpty);
    expect(find.byKey(feedback), findsNothing);
  });

  testWidgets('cancel and disabled gesture do not react', (tester) async {
    final reactions = <VideoSwipeReaction>[];
    await tester.pumpWidget(player(reactions));
    final gesture = await tester.startGesture(tester.getCenter(find.byType(VideoReactionSwipe)));
    await gesture.moveBy(const Offset(160, 0));
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(reactions, isEmpty, reason: 'cancelled accepted drag must not react');
    expect(find.byKey(feedback), findsNothing);
    await tester.pumpWidget(player(reactions, enabled: false));
    await swipe(tester, const Offset(-160, 0));
    expect(reactions, isEmpty);
    await tester.pumpWidget(player(reactions));
    await swipe(tester, const Offset(-160, 0));
    expect(reactions, [VideoSwipeReaction.dislike], reason: 'real release after cancellation still reacts');
  });

  testWidgets('leaving page during exit cancels late callback', (tester) async {
    final reactions = <VideoSwipeReaction>[];
    await tester.pumpWidget(player(reactions));
    final gesture = await tester.startGesture(tester.getCenter(find.byType(VideoReactionSwipe)));
    await gesture.moveBy(const Offset(160, 0));
    await gesture.up();
    await tester.pump();
    await tester.pumpWidget(player(reactions, enabled: false));
    await tester.pumpAndSettle();
    expect(reactions, isEmpty);
    expect(find.byKey(feedback), findsNothing);
  });

  testWidgets('slider retains horizontal seek gestures', (tester) async {
    final reactions = <VideoSwipeReaction>[];
    var value = .4;
    await tester.pumpWidget(player(reactions, child: Center(
      child: StatefulBuilder(builder: (_, setState) => Slider(
        value: value, onChanged: (v) => setState(() => value = v),
      )),
    )));
    await tester.timedDrag(find.byType(Slider), const Offset(150, 0), const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(value, greaterThan(.4));
    expect(reactions, isEmpty);
    expect(find.byKey(feedback), findsNothing);
  });
}
