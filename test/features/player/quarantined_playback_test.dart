import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:xflow/core/models/local_video_reaction.dart';
import 'package:xflow/core/models/tweet.dart';
import 'package:xflow/features/cast/cast_video_button.dart';
import 'package:xflow/features/feed/local_video_reactions_provider.dart';
import 'package:xflow/features/player/player_pool_provider.dart';
import 'package:xflow/features/player/temporary_playback_failures.dart';
import 'package:xflow/features/player/widgets/media_container.dart';
import 'package:xflow/features/settings/settings_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  testWidgets('quarantined playback is not retried when visibility returns', (
    tester,
  ) async {
    temporaryPlaybackFailures.clear('1000000000000000001');
    addTearDown(
      () => temporaryPlaybackFailures.clear('1000000000000000001'),
    );
    final platform = FakePlatformPlayer();
    final player = Player(platformPlayer: platform);
    final controller = FakeVideoController(player);
    var instance = PlayerInstance(player, controller)..prepared = true;
    final instances = {'1000000000000000001': instance};
    final pool = FakePlayerPool(instances);
    final tweet = Tweet(
      id: '1000000000000000001',
      text: 'test',
      userHandle: 'test',
      mediaUrls: ['https://example.com/video.mp4'],
      isVideo: true,
      durationMs: 20000,
    );
    final container = ProviderContainer(
      overrides: [
        playerPoolProvider.overrideWith(
          () => pool,
        ),
        activeCastTweetProvider.overrideWith(() => InactiveCast()),
        localVideoReactionsProvider.overrideWith(() => EmptyReactions()),
        settingsProvider.overrideWith(() => TestSettings()),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await player.dispose();
    });

    Widget buildPlayer(bool visible) => UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: TiktokMediaContainer(
            tweet: tweet,
            isVisible: visible,
            onPlaybackError: () {},
          ),
        ),
      ),
    );

    await tester.pumpWidget(buildPlayer(true));
    await tester.pump();
    platform.completeOpen();
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();

    expect(temporaryPlaybackFailures.contains(tweet.id), isTrue);
    final opensAfterFailure = platform.openCount;
    final playsAfterFailure = platform.playCount;

    await tester.pumpWidget(buildPlayer(false));
    await tester.pump();
    await tester.pumpWidget(buildPlayer(true));
    await tester.pump();
    await tester.pump(const Duration(seconds: 16));

    expect(platform.openCount, opensAfterFailure);
    expect(platform.playCount, playsAfterFailure);
    expect(find.text('Réessayer'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final replacementPlatform = FakePlatformPlayer();
    replacementPlatform.completeOpen();
    final replacementPlayer = Player(platformPlayer: replacementPlatform);
    final replacement = PlayerInstance(
      replacementPlayer,
      FakeVideoController(replacementPlayer),
    )..prepared = true;
    addTearDown(replacementPlayer.dispose);
    pool.replaceForTest(tweet.id, replacement);
    await tester.pump();
    await tester.pump(const Duration(seconds: 16));

    expect(replacementPlatform.playCount, 0);
    expect(find.text('Réessayer'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Réessayer'));
    await tester.pump();
    await tester.pump();

    expect(temporaryPlaybackFailures.contains(tweet.id), isFalse);
    expect(replacementPlatform.playCount, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('manual retry reopens a player whose pool preparation failed', (
    tester,
  ) async {
    const id = '1000000000000000002';
    temporaryPlaybackFailures.clear(id);
    addTearDown(() => temporaryPlaybackFailures.clear(id));
    final platform = FakePlatformPlayer();
    final player = Player(platformPlayer: platform);
    final instance = PlayerInstance(player, FakeVideoController(player))
      ..prepared = true;
    final pool = FakePlayerPool({id: instance});
    final tweet = Tweet(
      id: id,
      text: 'test',
      userHandle: 'test',
      mediaUrls: ['https://example.com/video.mp4'],
      isVideo: true,
      durationMs: 20000,
    );
    final container = ProviderContainer(
      overrides: [
        playerPoolProvider.overrideWith(() => pool),
        activeCastTweetProvider.overrideWith(() => InactiveCast()),
        localVideoReactionsProvider.overrideWith(() => EmptyReactions()),
        settingsProvider.overrideWith(() => TestSettings()),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await player.dispose();
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: TiktokMediaContainer(
              tweet: tweet,
              isVisible: true,
              onPlaybackError: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    platform.completeOpen();
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();

    instance.prepared = false;
    pool.replaceForTest(id, instance);
    await tester.pump();

    expect(instance.prepared, isFalse);
    expect(temporaryPlaybackFailures.contains(id), isTrue);
    expect(find.text('Réessayer'), findsOneWidget);
    final opensAfterFailure = platform.openCount;

    await tester.tap(find.text('Réessayer'));
    await tester.pump();
    platform.completeOpen();
    await tester.pump();
    await tester.pump();

    expect(platform.openCount, greaterThan(opensAfterFailure));
    expect(platform.playCount, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  test('manual replay clears only the selected quarantine', () {
    final failures = TemporaryPlaybackFailures();
    failures.mark('selected');
    failures.mark('other');

    expect(failures.contains('selected'), isTrue);
    failures.clear('selected');

    expect(failures.contains('selected'), isFalse);
    expect(failures.contains('other'), isTrue);
  });
}

class FakeVideoController implements VideoController {
  FakeVideoController(this.player) {
    final controller = FakePlatformVideoController(player);
    platform.complete(controller);
    notifier.value = controller;
    id.value = 1;
  }

  @override
  final Player player;

  @override
  final platform = Completer<PlatformVideoController>();

  @override
  final notifier = ValueNotifier<PlatformVideoController?>(null);

  @override
  final id = ValueNotifier<int?>(null);

  @override
  final rect = ValueNotifier<Rect?>(null);

  @override
  Future<void> setSize({int? width, int? height}) async {}

  @override
  Future<void> get waitUntilFirstFrameRendered async {}
}

class FakePlatformVideoController extends PlatformVideoController {
  FakePlatformVideoController(Player player)
    : super(player, const VideoControllerConfiguration()) {
    id.value = 1;
  }

  @override
  Future<void> setSize({int? width, int? height}) async {}
}

class FakePlatformPlayer extends PlatformPlayer {
  FakePlatformPlayer() : super(configuration: const PlayerConfiguration());

  int openCount = 0;
  int playCount = 0;
  final List<Completer<void>> pendingOpens = [];
  bool failNextOpen = false;

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    openCount++;
    if (failNextOpen) {
      failNextOpen = false;
      throw StateError('simulated open failure');
    }
    final completer = Completer<void>();
    pendingOpens.add(completer);
    return completer.future;
  }

  void completeOpen() {
    state = state.copyWith(duration: const Duration(seconds: 20));
    durationController.add(const Duration(seconds: 20));
    for (final completer in pendingOpens) {
      if (!completer.isCompleted) completer.complete();
    }
    pendingOpens.clear();
  }

  @override
  Future<void> play() async {
    playCount++;
    state = state.copyWith(playing: true);
    playingController.add(true);
  }

  @override
  Future<void> pause() async {
    state = state.copyWith(playing: false);
    playingController.add(false);
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> seek(Duration duration) async {
    state = state.copyWith(position: duration);
    positionController.add(duration);
  }

  @override
  Future<void> setVolume(double volume) async {
    state = state.copyWith(volume: volume);
    volumeController.add(volume);
  }
}

class FakePlayerPool extends PlayerPoolNotifier {
  FakePlayerPool(this.instances);

  final Map<String, PlayerInstance> instances;

  @override
  Map<String, PlayerInstance> build() => instances;

  void replaceForTest(String id, PlayerInstance replacement) {
    state = {...state, id: replacement};
  }
}

class InactiveCast extends ActiveCastTweetNotifier {
  @override
  String? build() => null;
}

class EmptyReactions extends LocalVideoReactionsNotifier {
  @override
  Map<String, LocalVideoReaction> build() => {};
}

class TestSettings extends SettingsNotifier {
  @override
  SettingsState build() => SettingsState(
    isInitialized: true,
    autoplay: true,
    playbackRetryLimit: 1,
  );
}
