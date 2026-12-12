import 'package:flutter_test/flutter_test.dart';
import 'package:xflow/core/models/local_video_reaction.dart';
import 'package:xflow/core/models/tweet.dart';
import 'package:xflow/features/feed/local_recommendation_profile.dart';

Tweet video(String id, String caption) => Tweet(
  id: id,
  text: caption,
  userHandle: '@creator',
  isVideo: true,
  mediaUrls: const ['https://video.twimg.com/demo.mp4'],
);

LocalVideoReaction feedback(String id, int value, String caption) =>
    LocalVideoReaction(
      videoId: id, value: value, caption: caption, author: '@creator',
    );

void main() {
  test('local likes seed personalized topics without a subscribed hashtag', () {
    final reactions = {
      'liked': feedback('liked', 1, '#Babyfoot #Kickertournament super match'),
    };
    final topics = personalizedVideoTopics([], reactions);
    expect(topics, contains('babyfoot'));
    expect(topics, contains('kickertournament'));
  });

  test('a refusal cannot wipe out a liked subject', () {
    final reactions = {
      'liked': feedback('liked', 1, '#Babyfoot #Cats amazing'),
      'disliked': feedback('disliked', -1, '#Cats #Animals'),
    };
    final topics = personalizedVideoTopics([], reactions);
    expect(topics, contains('babyfoot'));
    expect(topics, contains('cats'));
    expect(topics.first, 'babyfoot');
  });

  test('only a rejected clip is excluded, not all clips with its tag', () {
    final reactions = {
      'bad': feedback('bad', -1, 'Impossible de voir ce #Horror trailer'),
    };
    expect(excludedByFeedback(video('bad', 'No information'), reactions), isTrue);
    expect(excludedByFeedback(video('next', 'New #Horror movie'), reactions), isFalse);
    expect(excludedByFeedback(video('other', '#Babyfoot match'), reactions), isFalse);
  });

  test('two matching descriptive words suppress a genre without hashtags', () {
    final reactions = {
      'bad': feedback('bad', -1, 'Boring underwater cave exploration'),
    };
    final a = video('a', 'underwater cave expedition');
    final b = video('b', 'underwater football match');
    expect(rankByFeedback([a,b], reactions), [b,a]);
    expect(excludedByFeedback(a, reactions), isFalse);
  });

  test('topic penalties decay, explicit rejection stays', () {
    final at = DateTime.utc(2026,1,1);
    final bad = LocalVideoReaction(videoId: 'bad', author:'@a', caption:'#F1',
        value:-1, updatedAtMs: at.millisecondsSinceEpoch);
    expect(recentPenalties([bad], now: at)['f1'], 2);
    expect(recentPenalties([bad,bad], now: at)['f1'], 4);
    expect(recentPenalties([bad], now: at.add(const Duration(days:7)))['f1'], 1);
    expect(recentPenalties([bad], now: at.add(const Duration(days:30))), isEmpty);
    expect(excludedByFeedback(video('bad',''), {'bad':bad}), isTrue);
  });

  test('liked exact  test('liked exact video stays visible even if it overlaps a rejected genre', () {
    final reactions = {
      'bad': feedback('bad', -1, '#Surfing tonight'),
      'good': feedback('good', 1, '#Surfing special'),
    };
    expect(excludedByFeedback(video('good', '#Surfing special'), reactions),
        isFalse);
  });

  test('dislikes remove only matching videos, likes do not change X data', () {
    final reactions = {
      'bad': feedback('bad', -1, '#Horror bad'),
    };
    final items = filterByFeedback([
      video('bad', '#Horror games'),
      video('c', '#Babyfoot games'),
    ], reactions);
    expect(items.map((t) => t.id), ['c']);
  });
}
