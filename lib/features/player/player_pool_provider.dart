import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'video_audio_provider.dart';
import 'verified_video_durations.dart';
import '../../core/database/repository.dart';
import '../diagnostics/privacy_diagnostics.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class PlayerInstance {
  final Player player;
  final VideoController controller;

  bool disposed = false;
  bool prepared = false;
  StreamSubscription<Duration>? durationSubscription;
  void Function(String)? onShortVideo;
  Future<void> volumeTail = Future<void>.value();
  PlayerInstance(this.player, this.controller);

  void dispose() {
    // Media-kit documentation says VideoController might not need explicit dispose
    // if Player is disposed, but it's safer to check and follow best practices
    // especially for native resources.
    disposed = true;
    durationSubscription?.cancel();
    player.dispose();
  }
}

class PlayerPoolNotifier extends Notifier<Map<String, PlayerInstance>> {
  @override
  Map<String, PlayerInstance> build() {
    // One setting for all pooled videos. A fresh process always starts muted,
    // even when the previous application session played with sound on.
    ref.listen(videoMutedProvider, (before, muted) {
      for (final instance in state.values) {
        if (instance.prepared && !instance.disposed) unawaited(_applyVolume(instance));
      }
    });
    ref.onDispose(() {
      for (final instance in state.values) {
        instance.dispose();
      }
    });
    return {};
  }

  void warmup(String id, String url, {bool isLandscape = false, void Function(String)? onShortVideo}) {
    final existing = state[id];
    if (existing != null) {
      existing.onShortVideo = onShortVideo;
      if (onShortVideo != null) {
        if (verifiedVideoDurations.isShort(id)) onShortVideo(id);
      }
      return;
    }

    final player = Player();
    final controller = VideoController(
      player,
      configuration: const VideoControllerConfiguration(
        enableHardwareAcceleration: true,
      ),
    );
    // Must mute before opening media: no audible first frame at app launch.
    final instance = PlayerInstance(player, controller)..onShortVideo = onShortVideo;
    instance.durationSubscription = player.stream.duration.listen((duration) {
      if (instance.disposed || !ref.mounted) return;
      final ms = duration.inMilliseconds;
      if (!verifiedVideoDurations.update(id, ms)) return;
      unawaited(Repository.saveResolvedVideoDuration(id, ms).catchError((Object _) {}));
      if (verifiedVideoDurations.isShort(id) && instance.onShortVideo != null) {
        PrivacyDiagnostics.instance.record(DiagnosticEvent.videoPreloadTooShort);
        instance.onShortVideo?.call(id);
      }
    });
    state = {...state, id: instance};
    unawaited(_prepare(instance, url));
  }

  Future<void> _applyVolume(PlayerInstance instance) {
    instance.volumeTail = instance.volumeTail.then((_) async {
      if (instance.disposed || !ref.mounted) return;
      try {
        await instance.player.setVolume(ref.read(videoMutedProvider) ? 0 : 100);
      } catch (_) {
        if (!instance.disposed && ref.mounted) {
          PrivacyDiagnostics.instance.record(DiagnosticEvent.audioApplyFailed);
        }
      }
    });
    return instance.volumeTail;
  }

  Future<void> _prepare(PlayerInstance instance, String url) async {
    try {
      await _applyVolume(instance);
      if (instance.disposed || !ref.mounted) return;
      await instance.player.open(Media(url), play: false);
      if (instance.disposed || !ref.mounted) return;
      instance.prepared = true;
      // Refresh the visible page only after open(play: false) has completed.
      // An earlier play() can otherwise be undone by this initial open.
      if (state.values.contains(instance)) state = {...state};
      await _applyVolume(instance);
    } catch (_) {
      // The visible player has its own timeout/retry.
    }
  }

  void cleanupExcept(Set<String> activeIds) {
    final newState = <String, PlayerInstance>{};
    var didRemove = false;
    for (final entry in state.entries) {
      if (activeIds.contains(entry.key)) {
        newState[entry.key] = entry.value;
      } else {
        entry.value.dispose();
        didRemove = true;
      }
    }
    if (didRemove) state = newState;
  }
}

final playerPoolProvider =
    NotifierProvider<PlayerPoolNotifier, Map<String, PlayerInstance>>(
  PlayerPoolNotifier.new,
);
