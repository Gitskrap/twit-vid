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
    await tester.drag(find.byType(VideoReactionSwipe), const Offset(160, 0));
    await tester.drag(find.byType(VideoReactionSwipe), const Offset(-160, 0));
    await tester.drag(find.byType(VideoReactionSwipe), const Offset(0, -180));
    await tester.drag(find.byType(VideoReactionSwipe), const Offset(25, 0));
    expect(reactions, [VideoSwipeReaction.like, VideoSwipeReaction.dislike]);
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
    await tester.drag(find.byType(Slider), const Offset(150, 0));
    expect(value, greaterThan(.4));
    expect(reactions, isEmpty);
  });
}
