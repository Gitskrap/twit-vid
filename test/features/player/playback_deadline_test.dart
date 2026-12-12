import 'package:flutter/material.dart';
import 'package:xflow/features/player/widgets/media_container.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xflow/core/models/tweet.dart';
import 'package:xflow/features/player/playback_deadline.dart';
import 'package:xflow/features/player/widgets/video_download_button.dart';

Tweet sample(List<String> urls) => Tweet(id: '1', text: '', userHandle: '@a',
    mediaUrls: urls, isVideo: true);

void main() {
  testWidgets('manual control starts and pauses with an explicit tap', (tester) async {
    var playing = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, update) => ManualPlaybackButton(
        playing: playing, onPressed: () => update(() => playing = !playing),
      ),
    ))));
    await tester.tap(find.byTooltip('Lecture'));
    await tester.pump();
    expect(playing, isTrue);
    await tester.tap(find.byTooltip('Pause'));
    await tester.pump();
    expect(playing, isFalse);
  });

  testWidgets('one deadline per attempt, no stale callback after a swipe', (tester) async {
    final deadline = PlaybackDeadline();
    var count = 0;
    deadline.arm(() => count++);
    await tester.pump(const Duration(seconds: 5));
    deadline.arm(() => count += 5);
    await tester.pump(const Duration(seconds: 1));
    expect(count, 1);
    deadline.arm(() => count += 10);
    await tester.pump(const Duration(seconds: 4));
    deadline.invalidate();
    deadline.arm(() => count++);
    await tester.pump(const Duration(seconds: 2));
    expect(count, 1);
    await tester.pump(const Duration(seconds: 4));
    expect(count, 2);
  });

  testWidgets('opening a variant uses the same six-second budget', (tester) async {
    final deadline = PlaybackDeadline();
    var timedOut = false;
    deadline.arm(() => timedOut = true, elapsed: const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 2));
    expect(timedOut, isTrue);
  });

  test('only direct HTTPS MP4 variants can be downloaded', () {
    expect(downloadableMp4(sample(['https://video.twimg.com/movie.m3u8',
      'https://video.twimg.com.example.org/movie.mp4',
      'https://someone@video.twimg.com/movie.mp4',
      'http://video.twimg.com/movie.mp4'])), isNull);
  });

  testWidgets('download passes only the selected variant to Android', (tester) async {
    const channel = MethodChannel('fr.twittervideo.client/media');
    final messenger = tester.binding.defaultBinaryMessenger;
    MethodCall? sent;
    messenger.setMockMethodCallHandler(channel, (call) async {
      sent = call;
      return 'public';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const url = 'https://video.twimg.com/movie.mp4?tag=1';
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
        VideoDownloadButton(tweet: sample(['https://video.twimg.com/movie.m3u8', url])))));
    await tester.tap(find.byTooltip('Télécharger la vidéo'));
    await tester.pump();
    expect(sent?.method, 'downloadMp4');
    expect(sent?.arguments, url);
  });
}
