import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xflow/features/player/widgets/video_reaction_swipe.dart';

void main() {
  testWidgets('horizontal gestures react once; vertical and small gestures do not', (tester) async {
    final reactions = <VideoSwipeReaction>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: VideoReactionSwipe(
      enabled: true, onReaction: reactions.add,
      child: const SizedBox.expand(),
    ))));
    await tester.timedDrag(find.byType(VideoReactionSwipe), const Offset(160, 0), const Duration(milliseconds: 300));
    await tester.timedDrag(find.byType(VideoReactionSwipe), const Offset(-160, 0), const Duration(milliseconds: 300));
    await tester.drag(find.byType(VideoReactionSwipe), const Offset(0, -180));
    await tester.drag(find.byType(VideoReactionSwipe), const Offset(25, 0));
    expect(reactions, [VideoSwipeReaction.like, VideoSwipeReaction.dislike]);
  });
  testWidgets('cancel and disabled gesture do not react', (tester) async {
    final reactions = <VideoSwipeReaction>[];
    Future<void> render(bool enabled) => tester.pumpWidget(MaterialApp(home: Scaffold(body: VideoReactionSwipe(
      enabled: enabled, onReaction: reactions.add, child: const SizedBox.expand(),
    ))));
    await render(true);
    final gesture = await tester.startGesture(tester.getCenter(find.byType(VideoReactionSwipe)));
    await gesture.moveBy(const Offset(160, 0));
    await gesture.cancel();
    expect(reactions, isEmpty, reason: 'cancelled accepted drag must not react');
    await render(false);
    await tester.timedDrag(find.byType(VideoReactionSwipe), const Offset(-160, 0), const Duration(milliseconds: 300));
    expect(reactions, isEmpty);
    await render(true);
    await tester.timedDrag(find.byType(VideoReactionSwipe), const Offset(-160, 0), const Duration(milliseconds: 300));
    expect(reactions, [VideoSwipeReaction.dislike], reason: 'a real release after cancellation still reacts');
  });
  testWidgets('slider retains horizontal seek gestures', (tester) async {
    final reactions = <VideoSwipeReaction>[];
    var value = .4;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: VideoReactionSwipe(
      enabled: true, onReaction: reactions.add,
      child: Center(child: StatefulBuilder(builder: (_, setState) => Slider(
        value: value, onChanged: (v) => setState(() => value = v),
      ))),
    ))));
    await tester.timedDrag(find.byType(Slider), const Offset(150, 0), const Duration(milliseconds: 300));
    expect(value, greaterThan(.4));
    expect(reactions, isEmpty);
  });
}
