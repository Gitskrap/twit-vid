import 'package:flutter_test/flutter_test.dart';
import 'package:xflow/core/client/search_endpoint_backoff.dart';
import 'package:xflow/core/client/twitter_client.dart';
import 'package:xflow/core/models/tweet.dart';
import 'package:xflow/features/search/video_search_utils.dart';

void main() {
  test('search backoff expires without bypassing unavailable operations', () {
    var now = DateTime(2026, 12, 7);
    final backoff = SearchEndpointBackoff(now: () => now);
    const operation = ('path', 'GET');
    backoff.rejected(operation, 404);
    expect(backoff.available(operation), false);
    expect(backoff.available(('path', 'POST')), true);
    backoff.pause(const Duration(seconds: 30));
    expect(backoff.coolingDown, true);
    now = now.add(const Duration(seconds: 30));
    expect(backoff.coolingDown, false);
    expect(backoff.available(operation), false);
    now = now.add(const Duration(minutes: 5));
    expect(backoff.available(operation), true);
    backoff.rejected(operation, 400);
    backoff.reset();
    expect(backoff.available(operation), true);
  });

  test('three consecutive no-progress pages retire only their lane', () {
    final lane = VideoSearchLane('example', publicSource: false, top: true);
    for (var i = 0; i < 2; i++) {
      lane.acceptCursor('cursor$i');
      expect(lane.recordPageProgress(0), isFalse);
    }
    lane.acceptCursor('cursor2');
    expect(lane.recordPageProgress(0), isTrue);
    expect(lane.exhausted, isTrue);
    final next = VideoSearchLane('example', publicSource: false, top: false);
    expect(next.recordPageProgress(0), isFalse);
    expect(next.recordPageProgress(1), isFalse);
    expect(next.recordPageProgress(0), isFalse);
    expect(next.recordPageProgress(0), isFalse);
    expect(next.exhausted, isFalse);
  });
  test('explicit hashtag search never drops its constraint', () {
    expect(videoSearchVariants('#velo montagne neige route'), ['#velo montagne neige route']);
  });
  test('timeline reads moduleItems and visibility-wrapped tweets and typed cursors', () {
    final result = <String, dynamic>{
      '__typename': 'TweetWithVisibilityResults',
      'tweet': {
        'rest_id': '123',
        'legacy': {
          'full_text': 'example',
          'extended_entities': {'media': [
            {'type': 'photo', 'media_url_https': 'https://pbs.twimg.com/photo.jpg'},
            {'type': 'video', 'media_url_https': 'https://pbs.twimg.com/thumb.jpg',
             'video_info': {'duration_millis': 20000, 'variants': [
               {'url': 'https://video.twimg.com/example.mp4', 'bitrate': 100}
             ]}}
          ]}
        }
      }
    };
    final page = TwitterClient().parseTimeline({
      'instructions': [
        {'type': 'TimelineAddToModule', 'moduleItems': [
          {'item': {'itemContent': {'tweet_results': {'result': result}}}}
        ]},
        {'type': 'TimelineAddEntries', 'entries': [
          {'entryId': 'custom-cursor', 'content': {'cursorType': 'Bottom', 'value': 'next'}}
        ]}
      ]
    });
    expect(page.cursorBottom, 'next');
    expect(page.tweets, hasLength(1));
    expect(page.tweets.single.mediaUrls, ['https://video.twimg.com/example.mp4']);
    expect(page.tweets.single.durationMs, 20000);
  });

  test('long queries are exact first and broaden only to relevant words', () {
    final variants = videoSearchVariants('vélo gravel dans les Alpes françaises');
    expect(variants.first, 'vélo gravel dans les Alpes françaises');
    expect(variants, contains('vélo gravel Alpes françaises'));
    expect(variants.every((v) => v.split(' ').length >= 2), true);
    expect(videoSearchVariants('@example'), ['@example']);
    expect(videoSearchVariants('from:example vélo gravel Alpes'), ['from:example vélo gravel Alpes']);
  });
  test('cursor advances across empty filtered pages, detects cycles per lane', () {
    final plan = videoSearchPlan('vélo gravel Alpes françaises', authenticated: true, top: true);
    final lane = plan.first;
    lane.acceptCursor('first');
    expect(lane.exhausted, false);
    lane.acceptCursor('second');
    expect(lane.cursor, 'second');
    lane.acceptCursor('first');
    expect(lane.exhausted, true);
    expect(plan[1].cursor, isNull);
    expect(plan[1].exhausted, false);
    expect(plan[1].query, lane.query);
    expect(plan[1].top, isFalse);
  });
  test('dedupe across pages and variants, retaining long duration guard', () {
    Tweet clip(String id, String path, int duration) => Tweet(
      id: id, text: '', userHandle: '@example', isVideo: true,
      mediaUrls: ['https://video.twimg.com/$path.mp4?token=$id'], durationMs: duration,
    );
    final seen = VideoSearchSeen();
    final first = clip('a', 'one', 15001);
    expect(seen.add([clip('short', 'short', 15000), first]), [first]);
    expect(seen.add([first, clip('b', 'one', 20000)]), isEmpty);
    expect(seen.add([clip('c', 'two', 20000)]), hasLength(1));
  });
  test('cache matches multiple meaningful terms, not unrelated results', () {
    expect(cachedVideoSearchScore('vélo gravel Alpes françaises', 'vélo gravel dans les Alpes françaises'), 4);
    expect(cachedVideoSearchScore('vélo gravel Alpes', 'vélo gravel dans les Alpes françaises'), 3);
    expect(cachedVideoSearchScore('vélo urbain', 'vélo gravel dans les Alpes françaises'), 0);
  });

  test('search terms accept keywords and hashtags', () {
    expect(normalizeVideoSearch('  football   féminin '), 'football féminin');
    expect(normalizeVideoSearch(' #Paris\n spectacle '), '#Paris spectacle');
    expect(normalizeVideoSearch('   '), isEmpty);
  });
  test('search enforces strict 15 second boundary; unknown stays for validation', () {
    Tweet clip(String id, int? duration) => Tweet(
      id: id, text: '', userHandle: '@example', isVideo: true,
      mediaUrls: ['https://video.twimg.com/clip.mp4'], durationMs: duration,
    );
    final unknown = clip('unknown', null);
    final valid = clip('valid', 15001);
    expect(videoSearchResults([clip('short', 14999), clip('exact', 15000), valid, unknown]), [valid, unknown]);
  });
  test('all public accounts can appear, but only playable MP4s are kept', () {
    final video = Tweet(
      id: '123', text: 'Football', userHandle: '@not_followed',
      isVideo: true,
      mediaUrls: const ['https://video.twimg.com/clip.mp4?tag=12'],
    );
    final image = Tweet(
      id: '124', text: 'Image', userHandle: '@other',
      mediaUrls: const ['https://pbs.twimg.com/image.jpg'],
    );
    final hls = Tweet(
      id: '125', text: 'HLS', userHandle: '@other',
      isVideo: true, mediaUrls: const ['https://video.twimg.com/clip.m3u8'],
    );
    expect(videoSearchResults([video, image, hls, video]), [video]);
  });
}
