import 'package:flutter_test/flutter_test.dart';
import 'package:xflow/core/models/tweet.dart';
import 'package:xflow/features/cast/cast_autoplay_queue.dart';

Tweet video(String id, {int? lengthMs = 40000, bool video = true}) => Tweet(
  id: id,
  text: '#nature',
  userHandle: '@author',
  isVideo: video,
  durationMs: lengthMs,
  mediaUrls: const ['https://video.twimg.com/a.mp4'],
);

void main() {
  test('A to B to A cancels the late B confirmation', () async {
    final selections = CastSelections();
    expect(selections.request('a', confirmed: 'a', busy: false), isFalse);
    expect(selections.request('b', confirmed: 'a', busy: false), isTrue);
    final loadingB = selections.revision;
    final interrupted = selections.interrupted;
    expect(selections.request('a', confirmed: 'a', busy: true), isTrue);
    await interrupted;
    expect(loadingB, isNot(selections.revision));
    final last = selections.revision;
    selections.invalidate();
    expect(last, isNot(selections.revision));
  });

  test('automatic Cast verifies uncertain duration and rejects timeouts', () async {
    final unknown = video('unknown', lengthMs: null);
    expect(await canAutoCast(unknown, (_) async => null), isFalse);
    expect(await canAutoCast(unknown, (_) async => 15000), isFalse);
    expect(await canAutoCast(unknown, (_) async => 15001), isTrue);
    expect(await canAutoCast(video('known'), (_) => throw StateError('unneeded')), isTrue);
  });

  test('old or premature media finishes never advance Cast', () {
    bool finish({bool loading = false, bool confirmed = true, int? expected = 2,
      int reported = 2, bool idle = true, bool finished = true}) =>
        isConfirmedCastFinish(loading: loading, confirmedPlaying: confirmed,
            expectedSession: expected, reportedSession: reported,
            idle: idle, finished: finished);
    expect(finish(), true);
    expect(finish(loading: true), false);
    expect(finish(confirmed: false), false);
    expect(finish(expected: null), false);
    expect(finish(reported: 1), false);
    expect(finish(idle: false), false);
    expect(finish(finished: false), false);
  });
  test('finished cast picks the next video in order', () {
    final queue = [video('a'), video('b'), video('c')];
    expect(nextCastVideo('a', queue, {'a'})?.id, 'b');
    expect(nextCastVideo('b', queue, {'a','b'})?.id, 'c');
  });

  test('does not loop the same video after end of playlist', () {
    final queue = [video('a'), video('b')];
    expect(nextCastVideo('b', queue, {'a','b'}), isNull);
  });

  test('skips previously cast and known short videos', () {
    final queue = [
      video('a'), video('short', lengthMs: 15000),
      video('seen'), video('fresh'), video('later'),
    ];
    expect(nextCastVideo('a', queue, {'a','seen'})?.id, 'fresh');
  });

  test('ignores non-video entries and missing current item', () {
    expect(nextCastVideo('a', [video('a'), video('image', video:false)], {'a'}),
      isNull);
    expect(nextCastVideo('unknown', [video('a')], {}), isNull);
  });
}
