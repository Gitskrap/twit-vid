import 'dart:async';
import '../temporary_playback_failures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:intl/intl.dart';
import '../../../core/models/tweet.dart';
import '../../../core/database/repository.dart';
import '../../../core/utils/media_cache_manager.dart';
import '../../../core/utils/app_logger.dart';
import '../../feed/widgets/text_tweet_card.dart';
import '../player_pool_provider.dart';
import '../../settings/settings_provider.dart';
import '../../feed/local_video_reactions_provider.dart';
import '../../feed/persistent_fullscreen_provider.dart';
import '../../diagnostics/privacy_diagnostics.dart';
import '../video_ui_provider.dart';
import 'video_seek_bar.dart';
import 'video_audio_button.dart';
import 'video_reaction_swipe.dart';
import '../../cast/cast_video_button.dart';
import '../../cast/cast_remote_controls.dart';

class TiktokMediaContainer extends ConsumerStatefulWidget {
  final Tweet tweet;
  final bool isVisible;
  final bool autoFullscreen;
  /// Home, search, hashtag and profile enforce the 15-second minimum.
  /// Existing liked videos remain accessible.
  final bool requireLongVideo;
  final bool persistentHomeFullscreen;
  final Widget Function(
          BuildContext context, VoidCallback? onFullscreen, bool isFullscreen)?
      overlayBuilder;
  final VoidCallback? onInvalidDuration;
  final VoidCallback? onPlaybackError;
  final VoidCallback? onDislike;
  final VoidCallback? onLikeAdvance;

  const TiktokMediaContainer({
    super.key,
    required this.tweet,
    required this.isVisible,
    this.autoFullscreen = false,
    this.requireLongVideo = false,
    this.persistentHomeFullscreen = false,
    this.overlayBuilder,
    this.onInvalidDuration,
    this.onPlaybackError,
    this.onDislike,
    this.onLikeAdvance,
  });

  @override
  ConsumerState<TiktokMediaContainer> createState() =>
      _TiktokMediaContainerState();
}

class _TiktokMediaContainerState extends ConsumerState<TiktokMediaContainer> {
  final GlobalKey<VideoState> _videoKey = GlobalKey<VideoState>();
  int _imageIndex = 0;
  int _retryCount = 0;
  bool _isAutoFullscreenDone = false;
  StreamSubscription? _errorSubscription;
  StreamSubscription? _completedSubscription;
  StreamSubscription<Duration>? _watchPositionSubscription;
  Player? _watchedPlayer;
  Duration? _previousWatchPosition;
  int _watchedMs = 0;
  int _recordedWatchSeconds = 0;
  int? _resolvedDurationMs;
  int? _persistedDurationMs;
  Timer? _durationValidationTimer;
  bool _shortSkipped = false;
  bool _retryInFlight = false;
  bool _failureReported = false;
  bool _playbackStarted = false;
  Stopwatch? _startupClock;
  Timer? _startupTimer;
  Player? _subscribedPlayer;

  void _resetStartup() {
    _startupTimer?.cancel();
    _startupTimer = null;
    _startupClock = null;
    _playbackStarted = false;
    _failureReported = false;
    _retryInFlight = false;
  }

  void _armStartup(Player player) {
    if (_startupClock != null || _failureReported || _playbackStarted || !widget.isVisible) return;
    _startupClock = Stopwatch()..start();
    _startupTimer = Timer(const Duration(seconds: 6), () {
      if (!mounted || !widget.isVisible || _playbackStarted ||
          !identical(_subscribedPlayer, player) || !ref.read(settingsProvider).autoplay) return;
      PrivacyDiagnostics.instance.record(DiagnosticEvent.videoStartupTimeout);
      if (_retryInFlight) return;
      unawaited(_handleError(null));
    });
  }

  void _reportFailure() {
    if (!mounted || !widget.isVisible || _failureReported || _shortSkipped) return;
    _failureReported = true;
    _startupTimer?.cancel();
    PrivacyDiagnostics.instance.record(DiagnosticEvent.videoPlaybackFailed);
    temporaryPlaybackFailures.mark(widget.tweet.id);
    PrivacyDiagnostics.instance.record(DiagnosticEvent.videoTemporaryQuarantine);
    widget.onPlaybackError?.call();
  }

  void _skipShortOrUnknownVideo() {
    if (!mounted || !widget.isVisible || _shortSkipped) return;
    _shortSkipped = true;
    _startupTimer?.cancel();
    PrivacyDiagnostics.instance.record(DiagnosticEvent.videoSkippedTooShort);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.isVisible) (widget.onInvalidDuration ?? widget.onPlaybackError)?.call();
    });
  }

  void _trackActualWatchTime(Player player) {
    if (identical(_watchedPlayer, player)) return;
    _watchPositionSubscription?.cancel();
    _watchedPlayer = player;
    _watchedMs = 0;
    _previousWatchPosition = null;
    _recordedWatchSeconds = 0;
    _watchPositionSubscription = player.stream.position.listen((position) {
      if (mounted && widget.isVisible && player.state.playing &&
          !_playbackStarted && _startupClock != null && position > Duration.zero) {
        _playbackStarted = true;
        _startupTimer?.cancel();
        final latency = _startupClock!.elapsedMilliseconds;
        PrivacyDiagnostics.instance.record(DiagnosticEvent.videoPlaybackStarted,
            durationMs: latency);
      }
      if (!mounted || !widget.isVisible || !player.state.playing ||
          ref.read(activeCastTweetProvider) != null) {
        _previousWatchPosition = position;
        return;
      }
      final durationMs = _resolvedDurationMs ??
          widget.tweet.durationMs ?? player.state.duration.inMilliseconds;
      if (durationMs <= 15000) {
        _previousWatchPosition = position;
        return;
      }
      final delta = _previousWatchPosition == null
          ? 0
          : position.inMilliseconds - _previousWatchPosition!.inMilliseconds;
      _previousWatchPosition = position;
      // Count only contiguous actual playback: seeking doesn't fake watching.
      if (delta > 0 && delta <= 2000) _watchedMs += delta;
      final seconds = (_watchedMs ~/ 1000).clamp(0, durationMs ~/ 1000).toInt();
      if (seconds - _recordedWatchSeconds >= 7) {
        final increment = seconds - _recordedWatchSeconds;
        _recordedWatchSeconds = seconds;
        final watched = widget.tweet.copyWith(durationMs: durationMs);
        unawaited(Repository.recordMeaningfulVideoWatch(
            watched, watchedSeconds: increment));
      }
    });
  }

  @override
  void didUpdateWidget(TiktokMediaContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tweet.id != widget.tweet.id) {
      _errorSubscription?.cancel();
      _completedSubscription?.cancel();
      _watchPositionSubscription?.cancel();
      _durationValidationTimer?.cancel();
      _errorSubscription = null;
      _completedSubscription = null;
      _watchPositionSubscription = null;
      _watchedPlayer = null;
      _subscribedPlayer = null;
      _resetStartup();
      _previousWatchPosition = null;
      _watchedMs = 0;
      _recordedWatchSeconds = 0;
      _resolvedDurationMs = null;
      _persistedDurationMs = null;
      _shortSkipped = false;
      _retryCount = 0;
    }
    if (!oldWidget.isVisible && widget.isVisible) {
      _isAutoFullscreenDone = false;
      _resetStartup();
      _retryCount = 0;
      _shortSkipped = false;
      _previousWatchPosition = null;
      _watchedMs = 0;
      _recordedWatchSeconds = 0;
    } else if (oldWidget.isVisible && !widget.isVisible) {
      _resetStartup();
      _durationValidationTimer?.cancel();
      _durationValidationTimer = null;
      _previousWatchPosition = null;
      _watchedMs = 0;
    }
  }

  @override
  void dispose() {
    _errorSubscription?.cancel();
    _completedSubscription?.cancel();
    _watchPositionSubscription?.cancel();
    _durationValidationTimer?.cancel();
    _startupTimer?.cancel();
    super.dispose();
  }

  void _handleCompleted() async {
    if (!mounted || !widget.isVisible || ref.read(activeCastTweetProvider) != null) return;
    PrivacyDiagnostics.instance.record(DiagnosticEvent.videoPlaybackCompleted);

    // Exit fullscreen if active when video completes
    final state = _videoKey.currentState;
    if (state != null && state.isFullscreen()) {
      await state.exitFullscreen();
    }

    final settings = ref.read(settingsProvider);
    switch (settings.videoEndAction) {
      case VideoEndAction.pause:
        // Already stopped at the end
        break;
      case VideoEndAction.replay:
        final pool = ref.read(playerPoolProvider);
        final instance = pool[widget.tweet.id];
        instance?.player.seek(Duration.zero);
        instance?.player.play();
        break;
      case VideoEndAction.playNext:
        widget.onPlaybackError
            ?.call(); // Re-use the same callback for auto-advance
        break;
    }
  }

  Future<void> _handleError(dynamic error) async {
    if (!mounted || !widget.isVisible || ref.read(activeCastTweetProvider) != null ||
        _retryInFlight || _failureReported ||
        _shortSkipped) return;
    final player = _subscribedPlayer;
    final id = widget.tweet.id;
    if (player == null) return;
    final settings = ref.read(settingsProvider);
    PrivacyDiagnostics.instance.record(DiagnosticEvent.videoPlayerStreamError);
    if (_retryCount >= settings.playbackRetryLimit) {
      _reportFailure();
      return;
    }
    _retryInFlight = true;
    _retryCount++;
    PrivacyDiagnostics.instance.record(DiagnosticEvent.videoPlaybackRetry);
    try {
      final urls = widget.tweet.mediaUrls;
      if (urls.isEmpty) { _reportFailure(); return; }
      // Retry with another available bitrate/URL if possible, otherwise reopen.
      await player.open(Media(urls[_retryCount % urls.length]), play: false)
          .timeout(const Duration(seconds: 6));
      if (mounted && widget.isVisible && widget.tweet.id == id && identical(_subscribedPlayer, player)) {
        final duration = player.state.duration.inMilliseconds;
        if (widget.requireLongVideo && duration > 0 && duration <= 15000) {
          _skipShortOrUnknownVideo();
          return;
        }
        _startupClock = null;
        if (settings.autoplay && (!widget.requireLongVideo || duration > 15000 || (widget.tweet.durationMs ?? 0) > 15000)) {
          await player.play();
        }
        _armStartup(player);
      }
    } catch (_) {
      if (mounted && widget.tweet.id == id &&
          identical(_subscribedPlayer, player)) _reportFailure();
    } finally {
      if (mounted && widget.tweet.id == id &&
          identical(_subscribedPlayer, player)) {
        setState(() => _retryInFlight = false);
      }
    }
  }

  void _handleSwipeReaction(VideoSwipeReaction reaction) {
    if (!mounted || !widget.isVisible || widget.onLikeAdvance == null ||
        !widget.tweet.isVideo) return;
    final video = widget.tweet;
    final notifier = ref.read(localVideoReactionsProvider.notifier);
    final like = reaction == VideoSwipeReaction.like;
    PrivacyDiagnostics.instance.record(like
        ? DiagnosticEvent.videoSwipeLike : DiagnosticEvent.videoSwipeDislike);
    // Persist optimistically, just like the existing buttons. A right swipe
    // must not toggle an already-liked clip back to neutral.
    final save = like ? notifier.like(video) : notifier.reject(video);
    unawaited(save.catchError((Object error) {
      debugPrint('Unable to save swipe reaction: $error');
    }));
    unawaited(HapticFeedback.selectionClick());
    if (like) {
      widget.onLikeAdvance?.call();
    } else {
      (widget.onDislike ?? widget.onLikeAdvance)?.call();
    }
  }

  @override
  Widget build(BuildContext context) => VideoReactionSwipe(
    key: ValueKey(widget.tweet.id),
    enabled: widget.isVisible && widget.tweet.isVideo && widget.onLikeAdvance != null,
    onReaction: _handleSwipeReaction,
    child: _buildContent(context),
  );

  Widget _buildContent(BuildContext context) {
    if (widget.tweet.mediaUrls.isEmpty) {
      return Stack(
        children: [
          TextTweetCard(text: widget.tweet.text),
          if (widget.overlayBuilder != null)
            Positioned.fill(child: widget.overlayBuilder!(context, null, false)),
        ],
      );
    }

    if (!widget.tweet.isVideo) {
      return Stack(
        children: [
          _buildImageGallery(),
          if (widget.tweet.mediaUrls.length > 1)
            Positioned(
              bottom: 120, // Above the text overlay
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(widget.tweet.mediaUrls.length, (index) {
                  return Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _imageIndex == index
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.4),
                    ),
                  );
                }),
              ),
            ),
          if (widget.overlayBuilder != null)
            Positioned.fill(child: widget.overlayBuilder!(context, null, false)),
        ],
      );
    }

    final pool = ref.watch(playerPoolProvider);
    final instance = pool[widget.tweet.id];
    final cast = ref.watch(activeCastTweetProvider);
    if (cast != null && cast != '__diagnostic__') {
      _startupTimer?.cancel();
      _startupClock = null;
      _durationValidationTimer?.cancel();
      _durationValidationTimer = null;
      if (instance?.player.state.playing == true) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(instance!.player.pause());
        });
      }
      final isCurrentCast = cast == widget.tweet.id;
      return Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Colors.black),
        if (widget.tweet.thumbnailUrl?.isNotEmpty == true)
          CachedNetworkImage(imageUrl: widget.tweet.thumbnailUrl!,
              fit: BoxFit.contain,
              errorWidget: (_, _, _) => const SizedBox.shrink()),
        if (!isCurrentCast)
          const Center(child: Text('Synchronisation Chromecast…')),
        if (widget.isVisible && isCurrentCast) ...[
          if (widget.overlayBuilder != null)
            Positioned.fill(child: widget.overlayBuilder!(context, null, false)),
          Positioned(
            left: 8, right: 8,
            bottom: MediaQuery.paddingOf(context).bottom + 6,
            child: CastRemoteControls(key: ValueKey(cast),
              fallbackDurationMs: widget.tweet.durationMs),
          ),
        ],
      ]);
    }

    if (instance == null) {
      return const Center(child: CircularProgressIndicator());
    }

    // A pooled player can be evicted and recreated while a page survives.
    if (!identical(_subscribedPlayer, instance.player)) {
      _errorSubscription?.cancel();
      _completedSubscription?.cancel();
      _errorSubscription = null;
      _completedSubscription = null;
      _subscribedPlayer = instance.player;
      _resetStartup();
      _retryCount = 0;
    }
    _errorSubscription ??= instance.player.stream.error.listen(_handleError);
    _completedSubscription ??=
        instance.player.stream.completed.listen((completed) {
      if (completed) _handleCompleted();
    });

    final settings = ref.watch(settingsProvider);
    final videoUiHidden = ref.watch(videoUiHiddenProvider);
    _trackActualWatchTime(instance.player);
    if (widget.isVisible && settings.autoplay) {
      _armStartup(instance.player);
    } else {
      _startupTimer?.cancel();
      _startupTimer = null;
      _startupClock = null;
    }
    return StreamBuilder<Duration>(
      stream: instance.player.stream.duration,
      initialData: instance.player.state.duration,
      builder: (context, durationSnapshot) {
        final actualMs = (durationSnapshot.data ?? Duration.zero).inMilliseconds;
        if (actualMs > 0) _resolvedDurationMs = actualMs;
        final durationMs = actualMs > 0 ? actualMs : widget.tweet.durationMs;
        if (actualMs > 0 && widget.tweet.durationMs != actualMs && _persistedDurationMs != actualMs) {
          _persistedDurationMs = actualMs;
          unawaited(Repository.saveResolvedVideoDuration(widget.tweet.id, actualMs));
        }
        final isValidatedLong = !widget.requireLongVideo ||
            (durationMs != null && durationMs > 15000);

        if (widget.requireLongVideo && !isValidatedLong) {
          if (durationMs != null && durationMs > 0 &&
              durationMs <= 15000) {
            _durationValidationTimer?.cancel();
            _durationValidationTimer = null;
            _skipShortOrUnknownVideo();
          } else if (widget.isVisible && _durationValidationTimer == null) {
            // Unknown durations are not allowed through on faith. Give
            // media_kit time to probe the file, otherwise skip it.
            _durationValidationTimer = Timer(const Duration(seconds: 6), () {
              _durationValidationTimer = null;
              PrivacyDiagnostics.instance.record(
                  DiagnosticEvent.videoDurationUnknown);
              _skipShortOrUnknownVideo();
            });
          }
          if (instance.player.state.playing) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) unawaited(instance.player.pause());
            });
          }
          return const Center(child: CircularProgressIndicator());
        }

        _durationValidationTimer?.cancel();
        _durationValidationTimer = null;
        final shouldPlay = widget.isVisible && settings.autoplay && !_retryInFlight && !_failureReported && !_shortSkipped;
        if (instance.player.state.playing != shouldPlay) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            final nowShouldPlay =
                widget.isVisible && ref.read(settingsProvider).autoplay && !_retryInFlight && !_failureReported && !_shortSkipped;
            if (nowShouldPlay && !instance.player.state.playing) {
              unawaited(instance.player.play());
            } else if (!nowShouldPlay && instance.player.state.playing) {
              unawaited(instance.player.pause());
            }
          });
        }
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, result) async {
        final state = _videoKey.currentState;
        if (state != null && state.isFullscreen()) {
          await state.exitFullscreen();
        }
      },
      child: StreamBuilder(
        stream: instance.player.stream.error,
        builder: (context, snapshot) {
          if (_failureReported) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline,
                      color: Colors.white70, size: 48),
                  const SizedBox(height: 16),
                  const Text('Playback failed. Moving to next...',
                      style: TextStyle(color: Colors.white70)),

                ],
              ),
            );
          }

          // Determine orientation based on current player state
          Future<void> onFullscreen() async {
            if (widget.persistentHomeFullscreen) {
              // The feed owns fullscreen. A media_kit per-video fullscreen
              // route is destroyed on a vertical swipe.
              ref.read(persistentFullscreenProvider.notifier).toggle();
              return;
            }
            final state = _videoKey.currentState;
            if (state != null) {
              try {
                if (state.isFullscreen()) {
                  await state.exitFullscreen();
                } else {
                  // 1. Get latest dimensions
                  final width = instance.player.state.width;
                  final height = instance.player.state.height;
                  
                  // Use aspect ratio for better detection. 
                  // Default to portrait (isLandscape = false) if dimensions are missing or invalid.
                  final double aspectRatio = (width != null && height != null && height != 0) 
                      ? width / height 
                      : 0.0;
                  final isLandscape = aspectRatio > 1.0;

                  AppLogger.log('XFLOW: Fullscreen toggle. ID: ${widget.tweet.id} W: $width H: $height AR: $aspectRatio Landscape: $isLandscape');

                  // 2. Start orientation change immediately
                  if (isLandscape) {
                    await SystemChrome.setPreferredOrientations([
                      DeviceOrientation.landscapeLeft,
                      DeviceOrientation.landscapeRight,
                    ]);
                  } else {
                    await SystemChrome.setPreferredOrientations([
                      DeviceOrientation.portraitUp,
                    ]);
                  }

                  // 3. Enter fullscreen
                  await state.enterFullscreen();
                }
              } catch (e) {
                AppLogger.log('XFLOW: Error toggling fullscreen: $e');
              }
            }
          }

          // Handle auto-fullscreen if requested
          if (widget.isVisible && widget.autoFullscreen && !_isAutoFullscreenDone) {
            _isAutoFullscreenDone = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                final state = _videoKey.currentState;
                if (state != null && !state.isFullscreen()) {
                  onFullscreen();
                }
              }
            });
          }

          return Stack(
            children: [
              Positioned.fill(
                child: Center(
                  child: RepaintBoundary(
                    child: MaterialVideoControlsTheme(
                      normal: const MaterialVideoControlsThemeData(
                        displaySeekBar: false,
                        automaticallyImplySkipNextButton: false,
                        automaticallyImplySkipPreviousButton: false,
                      ),
                      fullscreen: MaterialVideoControlsThemeData(
                        displaySeekBar: false, // Custom layout below
                        automaticallyImplySkipNextButton: false,
                        automaticallyImplySkipPreviousButton: false,
                        buttonBarHeight: widget.tweet.createdAt == null
                            ? 100.0
                            : 100.0 +
                                MediaQuery.textScalerOf(context).scale(12) +
                                8,
                        bottomButtonBarMargin: EdgeInsets.zero,
                        primaryButtonBar: [
                          const Spacer(),
                          const MaterialPlayOrPauseButton(iconSize: 64),
                          const Spacer(),
                        ],
                        bottomButtonBar: [
                          Expanded(
                            child: Container(
                              color: Colors.black.withValues(alpha: 0.5),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16.0, vertical: 8.0),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  if (widget.tweet.createdAt != null)
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        'Posted ${DateFormat.yMMMd().add_Hm().format(widget.tweet.createdAt!.toLocal())}',
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  const MaterialSeekBar(),
                                  Row(
                                    children: [
                                      const MaterialPositionIndicator(),
                                      const Spacer(),
                                      const VideoAudioButton(),
                                      // Private like: never sends X API calls.
                                      MaterialCustomButton(
                                        onPressed: () => unawaited(
                                          ref.read(localVideoReactionsProvider.notifier)
                                              .toggle(widget.tweet, 1)),
                                        icon: Consumer(
                                          builder: (context, ref, child) {
                                            final value = ref.watch(
                                              localVideoReactionsProvider)
                                                .value?[widget.tweet.id]?.value ?? 0;
                                            return Icon(
                                              value == 1
                                                  ? Icons.favorite
                                                  : Icons.favorite_border,
                                              color: value == 1
                                                  ? const Color(0xFFFF637E)
                                                  : Colors.white,
                                            );
                                          },
                                        ),
                                      ),
                                      // Private dislike: hide and advance
                                      // immediately, including in fullscreen.
                                      MaterialCustomButton(
                                        onPressed: () {
                                          unawaited(ref.read(
                                              localVideoReactionsProvider.notifier)
                                              .reject(widget.tweet)
                                              .catchError((Object error) {
                                            debugPrint('Dislike save failed: $error');
                                          }));
                                          widget.onDislike?.call();
                                        },
                                        icon: Consumer(
                                          builder: (context, ref, child) {
                                            final value = ref.watch(
                                              localVideoReactionsProvider)
                                                .value?[widget.tweet.id]?.value ?? 0;
                                            return Icon(
                                              value == -1
                                                  ? Icons.thumb_down
                                                  : Icons.thumb_down_outlined,
                                              color: value == -1
                                                  ? const Color(0xFFFFB47E)
                                                  : Colors.white,
                                            );
                                          },
                                        ),
                                      ),
                                      // Exit Fullscreen Button
                                      MaterialCustomButton(
                                        onPressed: onFullscreen,
                                        icon: const Icon(Icons.fullscreen_exit),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      child: Video(
                        key: _videoKey,
                        controller: instance.controller,
                        fit: BoxFit.contain,
                        controls: (state) {
                          if (state.isFullscreen()) {
                            return MaterialVideoControls(state);
                          }
                          return Stack(
                            children: [
                              // Tapping the video hides only the UI chrome.
                              // No fullscreen player route or rotation is triggered.
                              Positioned.fill(
                                child: Semantics(
                                  button: true,
                                  label: videoUiHidden
                                      ? 'Réafficher les informations'
                                      : 'Masquer les informations',
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      ref.read(videoUiHiddenProvider.notifier)
                                          .toggle();
                                    },
                                  ),
                                ),
                              ),
                              if (!videoUiHidden && widget.overlayBuilder != null)
                                Positioned.fill(
                                  child: widget.overlayBuilder!(
                                    context,
                                    onFullscreen,
                                    false,
                                  ),
                                ),
                            ],
                          );
                        },
                        onExitFullscreen: () async {
                           await SystemChrome.setPreferredOrientations([
                             DeviceOrientation.portraitUp,
                             DeviceOrientation.landscapeLeft,
                             DeviceOrientation.landscapeRight,
                           ]);
                         },
                      ),
                    ),
                  ),
                ),
              ),
              // A visible, interactive timeline sits above Android's
              // gesture-navigation inset and takes horizontal drag gestures.
              if (!videoUiHidden && widget.isVisible)
                Positioned(
                  bottom: MediaQuery.paddingOf(context).bottom + 6,
                  left: 9,
                  right: 9,
                  child: Row(
                    children: [
                      Expanded(child: VideoSeekBar(player: instance.player)),
                      const SizedBox(width: 4),
                      const VideoAudioButton(),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
      },
    );
  }

  Widget _buildImageGallery() {
    if (widget.tweet.mediaUrls.length == 1) {
      return SizedBox.expand(
        child: Center(
          child: CachedNetworkImage(
            cacheManager: CustomMediaCacheManager.getInstance(),
            imageUrl: widget.tweet.mediaUrls.first,
            fit: BoxFit.contain,
            placeholder: (context, url) =>
                const Center(child: CircularProgressIndicator()),
            errorWidget: (context, url, error) => const Icon(Icons.error),
          ),
        ),
      );
    }

    return PageView.builder(
      scrollDirection: Axis.horizontal,
      itemCount: widget.tweet.mediaUrls.length,
      onPageChanged: (index) {
        setState(() {
          _imageIndex = index;
        });
      },
      itemBuilder: (context, index) {
        return SizedBox.expand(
          child: Center(
            child: CachedNetworkImage(
              cacheManager: CustomMediaCacheManager.getInstance(),
              imageUrl: widget.tweet.mediaUrls[index],
              fit: BoxFit.contain,
              placeholder: (context, url) =>
                  const Center(child: CircularProgressIndicator()),
              errorWidget: (context, url, error) => const Icon(Icons.error),
            ),
          ),
        );
      },
    );
  }
}
