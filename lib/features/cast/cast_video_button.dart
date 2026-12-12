import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/utils/lifecycle_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';

import '../../core/models/tweet.dart';
import 'package:media_kit/media_kit.dart' as media;
import '../../core/database/repository.dart';
import '../player/verified_video_durations.dart';
import '../player/temporary_playback_failures.dart';
import '../player/widgets/video_download_button.dart';
import '../../core/navigation/navigation_provider.dart';
import '../feed/feed_provider.dart';
import '../feed/local_recommendation_profile.dart';
import '../feed/local_video_reactions_provider.dart';
import '../feed/hashtag_blacklist_provider.dart';
import 'cast_autoplay_queue.dart';
import '../diagnostics/privacy_diagnostics.dart';
import 'local_video_proxy.dart';
import 'cast_quality.dart';
import 'cast_volume_control.dart';

/// The remote receiver fetches only MP4 bytes via an ephemeral LAN proxy.
/// It receives no tweet text, cookies, account data or mirrored phone screen.
/// The visible screen supplies its ordered queue. No videos are uploaded.
class CastPlaylistNotifier extends Notifier<List<Tweet>> {
  @override
  List<Tweet> build() => const [];

  void setQueue(List<Tweet> tweets) {
    state = List<Tweet>.unmodifiable(tweets);
  }
}

final castPlaylistProvider =
    NotifierProvider<CastPlaylistNotifier, List<Tweet>>(
  CastPlaylistNotifier.new,
);

final activeCastTweetProvider =
    NotifierProvider<ActiveCastTweetNotifier, String?>(
  ActiveCastTweetNotifier.new,
);

class ActiveCastTweetNotifier extends Notifier<String?> {
  StreamSubscription<GoogleCastSession?>? _sessionSubscription;
  StreamSubscription<GoggleCastMediaStatus?>? _mediaSubscription;
  LocalVideoCastProxy? _proxy;
  GoogleCastDevice? _activeDevice;
  CastQualityMode _activeQuality = CastQualityMode.auto;
  List<Tweet> _playlist = const [];
  final _castSessionIds = <String>{};
  int? _currentMediaSessionId;
  bool _advancing = false;
  bool _stoppedByUser = false;
  bool _loading = false;
  bool _homePlaylist = false;
  Tweet? _pendingSelection;
  bool _confirmedPlaying = false;
  final _selections = CastSelections();
  int get _selectionGeneration => _selections.revision;
  bool get changingSelection => _loading || _advancing || _pendingSelection != null;
  int _stopGeneration = 0;
  bool _keepAliveRequested = false;
  bool _lifecycleHandlerInstalled = false;
  bool _inBackground = false;
  Timer? _statusPoll;
  Timer? _disconnectGrace;
  static const _lifecycleChannel = MethodChannel('fr.twittervideo.client/cast_lifecycle');

  Future<void> _startKeepAlive() async {
    if (_keepAliveRequested) return;
    _keepAliveRequested = true;
    try {
      _installLifecycleHandler();
      final accepted = await _lifecycleChannel.invokeMethod<bool>('start');
      if (accepted != true) {
        _keepAliveRequested = false;
        PrivacyDiagnostics.instance.record(DiagnosticEvent.castKeepAliveFailed);
      }
    } catch (_) {
      _keepAliveRequested = false;
      PrivacyDiagnostics.instance.record(DiagnosticEvent.castKeepAliveFailed);
    }
  }

  Future<void> _stopKeepAlive() async {
    final requested = _keepAliveRequested;
    _keepAliveRequested = false;
    _statusPoll?.cancel();
    _statusPoll = null;
    _disconnectGrace?.cancel();
    _disconnectGrace = null;
    if (requested || _lifecycleHandlerInstalled) {
      try { await _lifecycleChannel.invokeMethod<void>('stop'); } catch (_) {}
    }
  }

  void _observeLifecycle(AppLifecycle next) {
    if (state == null && !_loading) return;
    if (next == AppLifecycle.paused || next == AppLifecycle.hidden) {
      if (!_inBackground) {
        _inBackground = true;
        PrivacyDiagnostics.instance.record(DiagnosticEvent.castBackgrounded);
      }
    } else if (next == AppLifecycle.resumed) {
      if (_inBackground) {
        _inBackground = false;
        PrivacyDiagnostics.instance.record(DiagnosticEvent.castResumed);
      }
      _consumeStatus(GoogleCastRemoteMediaClient.instance.mediaStatus);
      if (_activeDevice != null && !_stoppedByUser) {
        unawaited(_lifecycleChannel.invokeMethod<bool>('isRunning').then((running) async {
          if (!ref.mounted || _stoppedByUser || running == true) return;
          _keepAliveRequested = false;
          await _startKeepAlive();
        }).catchError((Object _) {}));
      }
    }
  }

  /// The visible page is the remote control while a Cast session is active.
  void selectFromPhone(Tweet tweet, List<Tweet> queue) {
    if (_activeDevice == null || _stoppedByUser || !tweet.isVideo ||
        tweet.mediaUrls.isEmpty || !_selections.request(tweet.id,
            confirmed: state, busy: changingSelection)) return;
    _playlist = List<Tweet>.from(queue);
    final nav = ref.read(navigationProvider);
    _homePlaylist = nav.currentTab == MainTab.media && !nav.isVideoSearchOpen &&
        nav.selectedUser == null && nav.selectedHashtag == null;
    _pendingSelection = tweet;
    PrivacyDiagnostics.instance.record(DiagnosticEvent.castPhoneSelection);
    unawaited(_drainSelection());
  }

  Future<void> _drainSelection() async {
    if (_loading || _advancing || _stoppedByUser) return;
    final next = _pendingSelection;
    final device = _activeDevice;
    if (next == null || device == null) return;
    _pendingSelection = null;
    final generation = _selectionGeneration;
    try {
      await play(next, device, quality: _activeQuality, automatic: true);
    } catch (_) {
      if (!ref.mounted || _stoppedByUser || generation != _selectionGeneration) return;
      PrivacyDiagnostics.instance.record(DiagnosticEvent.castPhoneSelectionFailed);
      // A refused LOAD leaves no confirmed session for the requested item.
      // Release our own session so the phone never stays on a dead remote.
      try { await stop(); } catch (_) {}
    }
  }

  /// Public Google-hosted MP4 for distinguishing connection failures from
  /// failures specific to Twitter's CDN, permissions or codecs.
  static final Uri testVideo = Uri.parse(
    'https://storage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4',
  );

  void _installLifecycleHandler() {
    if (_lifecycleHandlerInstalled) return;
    _lifecycleChannel.setMethodCallHandler((call) async {
      if (!ref.mounted) return;
      if (call.method == 'nativeStop') {
        PrivacyDiagnostics.instance.record(DiagnosticEvent.castNativeStop);
        try { await stop(); } catch (_) {}
      } else if (call.method == 'serviceStarted') {
        PrivacyDiagnostics.instance.record(DiagnosticEvent.castKeepAliveStarted);
      } else if (call.method == 'serviceFailed') {
        _keepAliveRequested = false;
        PrivacyDiagnostics.instance.record(DiagnosticEvent.castKeepAliveFailed);
      }
    });
    _lifecycleHandlerInstalled = true;
  }

  @override
  String? build() {
    ref.listen(lifecycleProvider, (_, next) => _observeLifecycle(next));
    ref.onDispose(() {
      if (_lifecycleHandlerInstalled) _lifecycleChannel.setMethodCallHandler(null);
      _statusPoll?.cancel();
      _disconnectGrace?.cancel();
      unawaited(_stopKeepAlive());
      _sessionSubscription?.cancel();
      _mediaSubscription?.cancel();
      _activeDevice = null;
      _stoppedByUser = true;
      final proxy = _proxy;
      if (proxy != null) unawaited(proxy.close());
    });
    return null;
  }

  void _watchSession() {
    _sessionSubscription ??=
        GoogleCastSessionManager.instance.currentSessionStream.listen((session) {
      if (_stoppedByUser || !ref.mounted) return;
      if (session != null && session.connectionState == GoogleCastConnectState.connected) {
        _disconnectGrace?.cancel();
        _disconnectGrace = null;
        return;
      }
      if (_loading || state == null || _disconnectGrace?.isActive == true) return;
      if (session == null || session.connectionState == GoogleCastConnectState.disconnected) {
        // SDK may briefly lose the session while Android changes activity state.
        _disconnectGrace = Timer(const Duration(seconds: 8), () {
          if (!ref.mounted || _stoppedByUser || _loading ||
              GoogleCastSessionManager.instance.hasConnectedSession) return;
          PrivacyDiagnostics.instance.record(DiagnosticEvent.castDisconnected);
          unawaited(stop().catchError((Object _) {}));
        });
      }
    });
  }

  Future<void> play(
    Tweet tweet,
    GoogleCastDevice device, {
    CastQualityMode quality = CastQualityMode.auto,
    bool automatic = false,
  }) async {
    if (_loading) throw StateError('Un chargement Cast est déjà en cours.');
    _loading = true;
    final selection = _selectionGeneration;
    final wasActive = state != null;
    final stopGeneration = _stopGeneration;
    var succeeded = false;
    _confirmedPlaying = false;
    _currentMediaSessionId = null;
    try {
    PrivacyDiagnostics.instance.record(DiagnosticEvent.castPlayStarted);
    if (!automatic) {
      final nav = ref.read(navigationProvider);
      _homePlaylist = nav.currentTab == MainTab.media && !nav.isVideoSearchOpen &&
          nav.selectedUser == null && nav.selectedHashtag == null;
      _pendingSelection = null;
      _stoppedByUser = false;
      _castSessionIds.clear();
      final latestQueue = ref.read(castPlaylistProvider);
      _playlist = latestQueue.any((t) => t.id == tweet.id)
          ? List<Tweet>.from(latestQueue)
          : [tweet, ...latestQueue];
      await _startKeepAlive();
    }
    if (_stoppedByUser || stopGeneration != _stopGeneration) throw StateError('Cast arrêté.');
    if (!tweet.isVideo || tweet.mediaUrls.isEmpty) {
      throw StateError('Cette publication ne comporte pas de vidéo.');
    }
    final urls = tweet.mediaUrls
        .map(Uri.tryParse)
        .whereType<Uri>()
        .where((url) => url.scheme == 'https' &&
            url.host == 'video.twimg.com' &&
            url.path.toLowerCase().endsWith('.mp4'))
        .toList();

    if (urls.isEmpty) {
      throw StateError('Aucun flux MP4 Twitter utilisable pour cette vidéo.');
    }
    // X returns MP4 files highest bitrate first. Auto attempts the
    // best variant, only trying lower quality if playback fails.
    final candidates = selectCastCandidates(urls, quality);
    Object? lastError;
    for (final candidate in candidates) {
      if (_stoppedByUser || stopGeneration != _stopGeneration) break;
      try {
        if (selection != _selectionGeneration) return;
        await _cast(device, candidate, tweetId: tweet.id);
        if (!ref.mounted || selection != _selectionGeneration || _stoppedByUser) return;
        _activeDevice = device;
        _activeQuality = quality;
        _castSessionIds.add(tweet.id);
        _watchPlaybackCompletion();
        PrivacyDiagnostics.instance.record(DiagnosticEvent.castPlaySucceeded);
        succeeded = true;
        return;
      } catch (error) {
        if (selection != _selectionGeneration) return;
        lastError = error;
      }
    }
    PrivacyDiagnostics.instance.record(DiagnosticEvent.castPlayFailed);
    throw StateError(
      'Lecture impossible en mode ${quality.label} '
      '(${candidates.length} qualité(s) testée(s)). '
      'Dernière erreur : $lastError',
    );
    } finally {
      _loading = false;
      if (!succeeded && !wasActive && !automatic && stopGeneration == _stopGeneration) {
        try { await stop(); } catch (_) {}
      }
      if (ref.mounted) unawaited(_drainSelection());
    }
  }

  Future<void> playTest(GoogleCastDevice device) async {
    _stoppedByUser = false;
    _castSessionIds.clear();
    _mediaSubscription?.cancel();
    _mediaSubscription = null;
    final generation = _stopGeneration;
    await _startKeepAlive();
    try {
      if (_stoppedByUser || generation != _stopGeneration) throw StateError('Cast arrêté.');
      await _cast(device, testVideo, tweetId: null);
    } catch (_) {
      await stop();
      rethrow;
    }
  }

  /// React only to a genuine end-of-media status: pause, buffering and
  /// user-requested STOP are not "next video" signals.
  void _watchPlaybackCompletion() {
    _mediaSubscription ??= GoogleCastRemoteMediaClient.instance.mediaStatusStream.listen(_consumeStatus);
    // Reconcile cached receiver status even if a platform stream event was
    // missed while the Flutter UI was paused; no new LOAD for stale FINISHED.
    _statusPoll ??= Timer.periodic(const Duration(seconds: 3), (_) {
      if (ref.mounted && !_stoppedByUser) {
        _consumeStatus(GoogleCastRemoteMediaClient.instance.mediaStatus);
      }
    });
  }

  void _consumeStatus(GoggleCastMediaStatus? status) {
    if (!ref.mounted || _loading || _stoppedByUser || _advancing || state == null ||
        state == '__diagnostic__' || status == null) return;
    if (!isConfirmedCastFinish(loading: _loading, confirmedPlaying: _confirmedPlaying,
        expectedSession: _currentMediaSessionId, reportedSession: status.mediaSessionID,
        idle: status.playerState.name.toLowerCase() == 'idle',
        finished: status.idleReason?.name.toLowerCase() == 'finished')) return;
    _confirmedPlaying = false;
    PrivacyDiagnostics.instance.record(DiagnosticEvent.castVideoFinished);
    if (_inBackground) PrivacyDiagnostics.instance.record(DiagnosticEvent.castBackgroundAutoNext);
    _advancing = true;
    unawaited(_playNextAutomatically().whenComplete(() {
      _advancing = false;
      if (ref.mounted) unawaited(_drainSelection());
    }));
  }

  Future<int?> _measureDuration(Tweet tweet) async {
    final url = downloadableMp4(tweet);
    if (url == null) return null;
    media.Player? probe;
    try {
      final player = probe = media.Player();
      Future<int> readDuration() async {
        await player.setVolume(0);
        await player.open(media.Media(url.toString()), play: false);
        final known = player.state.duration.inMilliseconds;
        if (known > 0) return known;
        return (await player.stream.duration.firstWhere((d) => d > Duration.zero))
            .inMilliseconds;
      }
      final ms = await readDuration().timeout(const Duration(seconds: 6));
      verifiedVideoDurations.update(tweet.id, ms);
      unawaited(Repository.saveResolvedVideoDuration(tweet.id, ms).catchError((Object _) {}));
      return ms;
    } catch (_) {
      PrivacyDiagnostics.instance.record(DiagnosticEvent.videoDurationUnknown);
      return null;
    } finally {
      try { await probe?.dispose(); } catch (_) {}
    }
  }

  Future<void> _playNextAutomatically() async {
    PrivacyDiagnostics.instance.record(DiagnosticEvent.castAutoNextStarted);
    final generation = _selectionGeneration;
    final finishedId = state;
    final device = _activeDevice;
    if (finishedId == null || device == null || _stoppedByUser) return;

    final currentQueue = ref.read(castPlaylistProvider);
    if (currentQueue.any((item) => item.id == finishedId)) {
      _playlist = List<Tweet>.from(currentQueue);
    }
    var next = nextCastVideo(finishedId, _playlist, _castSessionIds);
    if (next == null && _homePlaylist) {
      // Last clip: try to discover more videos in the app feed. Never loop
      // the finished clip, and never terminate the Cast session implicitly.
      try {
        await ref.read(feedNotifierProvider.notifier)
            .fetchMore().timeout(const Duration(seconds: 30));
        if (!ref.mounted || _stoppedByUser || generation != _selectionGeneration) return;
        final newFeed = ref.read(feedNotifierProvider).value?.tweets ?? const <Tweet>[];
        final candidates = newFeed.where((item) =>
          !(_castSessionIds.contains(item.id)) && !verifiedVideoDurations.isShort(item.id) &&
          !temporaryPlaybackFailures.contains(item.id) &&
          item.isVideo && item.mediaUrls.isNotEmpty &&
          (item.durationMs == null || item.durationMs! > 15000)).toList();
        if (candidates.isNotEmpty) {
          next = candidates.first;
          _playlist = [
            ..._playlist,
            ...candidates.where((item) =>
                !_playlist.any((old) => old.id == item.id)),
          ];
        }
      } catch (error) {
        debugPrint('Cast: no new videos could be loaded: $error');
      }
    }
    if (next == null || !ref.mounted || _stoppedByUser ||
        generation != _selectionGeneration) {
      PrivacyDiagnostics.instance.record(DiagnosticEvent.castAutoNextEmpty);
      return;
    }
    final reactions = ref.read(localVideoReactionsProvider).value;
    final blocked = ref.read(hashtagBlacklistProvider).value ?? const <String>[];
    var candidate = next;
    var attempts = 0;
    while (attempts < 4 && !_stoppedByUser && ref.mounted &&
        generation == _selectionGeneration) {
      attempts++;
      if (excludedByFeedback(candidate, reactions ?? const {},
          blockedHashtags: blocked) || !await canAutoCast(candidate, _measureDuration)) {
        if (!ref.mounted || _stoppedByUser || generation != _selectionGeneration) return;
        _castSessionIds.add(candidate.id);
      } else {
        try {
          if (!ref.mounted || _stoppedByUser || generation != _selectionGeneration) return;
          await play(candidate, device, quality: _activeQuality, automatic: true);
          if (!ref.mounted || _stoppedByUser || generation != _selectionGeneration) return;
          PrivacyDiagnostics.instance.record(DiagnosticEvent.castAutoNextSucceeded);
          return;
        } catch (error) {
          PrivacyDiagnostics.instance.record(DiagnosticEvent.castAutoNextFailed);
          debugPrint('Cast: next video unavailable');
          _castSessionIds.add(candidate.id);
        }
      }
      final following = nextCastVideo(
        finishedId, _playlist, _castSessionIds);
      if (following == null) return;
      candidate = following;
    }
  }

  Future<void> _cast(
    GoogleCastDevice device,
    Uri videoUrl, {
    required String? tweetId,
  }) async {
    _watchSession();
    final selection = _selectionGeneration;
    final generation = _stopGeneration;
    final sessions = GoogleCastSessionManager.instance;
    Future<void> ensureNotStopped() async {
      if (selection != _selectionGeneration && !_stoppedByUser) {
        throw StateError('Sélection remplacée');
      }
      if (!_stoppedByUser && generation == _stopGeneration && ref.mounted) return;
      if (_stoppedByUser && sessions.hasConnectedSession) {
        await sessions.endSessionAndStopCasting();
      }
      throw StateError('Cast arrêté.');
    }
    await ensureNotStopped();

    // Starting a Cast receiver and establishing a connected media session are
    // separate operations. Previously LOAD was fired immediately after
    // startSessionWithDevice(), and the receiver could still be connecting.
    if (sessions.hasConnectedSession &&
        sessions.currentSession?.device?.deviceID != device.deviceID) {
      await sessions.endSessionAndStopCasting();
    }
    if (!sessions.hasConnectedSession) {
      final accepted = await sessions.startSessionWithDevice(device);
      if (!accepted) {
        throw StateError('Le Chromecast a refusé la connexion.');
      }
      if (!sessions.hasConnectedSession) {
        await sessions.currentSessionStream
            .timeout(
              const Duration(seconds: 25),
              onTimeout: (sink) => sink.addError(
                TimeoutException('La connexion au téléviseur a expiré.'),
              ),
            )
            .firstWhere(
              (session) =>
                  session?.connectionState == GoogleCastConnectState.connected,
            );
      }
    }

    await ensureNotStopped();
    // On the X route the television downloads from this phone, not from the
    // X CDN. HTTP Range and browser-compatible CORS are forwarded locally.
    Uri castUrl = videoUrl;
    if (tweetId != null) {
      final previous = _proxy;
      _proxy = null;
      if (previous != null) await previous.close();
      final proxy = LocalVideoCastProxy();
      _proxy = proxy;
      try {
        castUrl = await proxy.start(videoUrl);
        await ensureNotStopped();
      } catch (_) {
        if (identical(_proxy, proxy)) _proxy = null;
        await proxy.close();
        rethrow;
      }
    } else {
      final previous = _proxy;
      _proxy = null;
      if (previous != null) await previous.close();
    }

    await ensureNotStopped();
    final client = GoogleCastRemoteMediaClient.instance;
    final previousMediaSessionId = client.mediaStatus?.mediaSessionID;
    // Never send user authentication headers to the Chromecast.
    await client.loadMedia(
      GoogleCastMediaInformationIOS(
        contentId: castUrl.toString(),
        contentUrl: castUrl,
        contentType: 'video/mp4',
        streamType: CastMediaStreamType.buffered,
        metadata: GoogleCastMovieMediaMetadata(
          title: tweetId == null ? 'Vidéo de test' : 'Vidéo',
          studio: 'Twitter vidéo',
          releaseDate: DateTime.now(),
        ),
      ),
      autoPlay: true,
      playPosition: Duration.zero,
    );

    // loadMedia only acknowledges sending a request. Do not report success or
    // pause the local player until the receiver confirms real playback.
    bool confirms(GoggleCastMediaStatus? status) {
      if (status == null) return false;
      final info = status.mediaInformation;
      final matches = info?.contentId == castUrl.toString() ||
          info?.contentUrl?.toString() == castUrl.toString();
      final isNew = previousMediaSessionId == null ||
          status.mediaSessionID != previousMediaSessionId;
      if (!matches || !isNew) return false;
      if (status.idleReason == GoogleCastMediaIdleReason.error) {
        throw StateError('Le Chromecast a refusé de lire la vidéo.');
      }
      return status.playerState == CastMediaPlayerState.playing;
    }
    await ensureNotStopped();
    final current = client.mediaStatus;
    GoggleCastMediaStatus? confirmed = current;
    if (!confirms(current)) {
      final result = Completer<GoggleCastMediaStatus>();
      final stream = client.mediaStatusStream.listen((status) {
        if (result.isCompleted) return;
        try {
          if (confirms(status)) result.complete(status);
        } catch (error) {
          result.completeError(error);
        }
      }, onError: (Object error) {
        if (!result.isCompleted) result.completeError(error);
      });
      try {
        confirmed = await Future.any<GoggleCastMediaStatus?>([
          result.future,
          _selections.interrupted.then<GoggleCastMediaStatus?>((_) => null),
        ]).timeout(const Duration(seconds: 25));
      } finally {
        await stream.cancel();
      }
    }

    await ensureNotStopped();
    if (selection != _selectionGeneration || confirmed == null) {
      throw StateError('Sélection remplacée');
    }
    _currentMediaSessionId = confirmed.mediaSessionID;
    _confirmedPlaying = true;
    state = tweetId ?? '__diagnostic__';
  }

  Future<void> stop() async {
    PrivacyDiagnostics.instance.record(DiagnosticEvent.castStopped);
    _stoppedByUser = true;
    _confirmedPlaying = false;
    _pendingSelection = null;
    _selections.invalidate();
    _stopGeneration++;
    _inBackground = false;
    _mediaSubscription?.cancel();
    _mediaSubscription = null;
    _activeDevice = null;
    _playlist = const [];
    _castSessionIds.clear();
    try {
      await GoogleCastSessionManager.instance.endSessionAndStopCasting();
    } finally {
      if (ref.mounted) state = null;
      final proxy = _proxy;
      _proxy = null;
      try {
        if (proxy != null) await proxy.close();
      } finally {
        await _stopKeepAlive();
      }
    }
  }
}

class CastVideoButton extends ConsumerWidget {
  const CastVideoButton({super.key, required this.tweet, this.compact = false});
  final Tweet tweet;
  final bool compact;

  static Future<void>? _initializing;

  static Future<void> _ensureInitialized() async {
    _initializing ??= GoogleCastContext.instance.setSharedInstanceWithOptions(
      GoogleCastOptionsAndroid(
        appId: GoogleCastDiscoveryCriteria.kDefaultApplicationId,
        stopCastingOnAppTerminated: true,
      ),
    );
    try {
      await _initializing;
      GoogleCastDiscoveryManager.instance.startDiscovery();
    } catch (_) {
      _initializing = null;
      rethrow;
    }
  }

  Future<void> _openCastPicker(BuildContext context) async {
    PrivacyDiagnostics.instance.record(DiagnosticEvent.castPickerOpened);
    if (!tweet.isVideo || tweet.mediaUrls.isEmpty) return;
    // The originating video widget may be unmounted while Cast connects.
    // Capture the app-scoped provider container before any await; never
    // access the disposed widget's WidgetRef from the bottom sheet.
    final providers = ProviderScope.containerOf(context, listen: false);
    try {
      await _ensureInitialized();
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cast non disponible : $error')),
      );
      return;
    }
    if (!context.mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF171A1F),
      builder: (sheetContext) {
        var busy = false;
        String? message;
        var isError = false;
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            Future<void> castTo(
              GoogleCastDevice device, {
              required bool diagnostic,
            }) async {
              if (busy) return;
              setSheetState(() {
                busy = true;
                isError = false;
                message = diagnostic
                    ? 'Connexion et lecture de la vidéo de test…'
                    : 'Connexion puis chargement de la vidéo X…';
              });
              try {
                if (diagnostic) {
                  await providers.read(activeCastTweetProvider.notifier).playTest(device);
                } else {
                  final quality =
                      await providers.read(castQualityModeProvider.future);
                  await providers.read(activeCastTweetProvider.notifier).play(
                    tweet,
                    device,
                    quality: quality,
                  );
                }
                if (!sheetContext.mounted) return;
                setSheetState(() {
                  message = diagnostic
                      ? 'Test réussi : le Cast fonctionne. Si la vidéo X échoue, '
                          'le problème vient probablement de son URL ou de son codec.'
                      : 'Lecture confirmée par le téléviseur.';
                  isError = false;
                });
              } catch (error) {
                if (!sheetContext.mounted) return;
                setSheetState(() {
                  isError = true;
                  message = diagnostic
                      ? 'Test Cast échoué : $error'
                      : 'Vidéo X non lue : $error\n\n'
                          'Teste le bouton de contrôle sur le même appareil pour '
                          'distinguer la connexion Cast de la lecture du flux X.';
                });
              } finally {
                if (sheetContext.mounted) setSheetState(() => busy = false);
              }
            }

            return SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Caster uniquement la vidéo',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Sans texte, commentaires ni copie de l’écran.',
                      style: TextStyle(color: Color(0xFFD0D8DD)),
                    ),
                    if (busy) ...[
                      const SizedBox(height: 16),
                      const LinearProgressIndicator(minHeight: 3),
                    ],
                    if (message != null) ...[
                      const SizedBox(height: 16),
                      SelectableText(
                        message!,
                        style: TextStyle(
                          color: isError
                              ? const Color(0xFFFFB4AB)
                              : const Color(0xFF70F0CE),
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Consumer(
                      builder: (context, qualityRef, _) {
                        final qualityAsync =
                            qualityRef.watch(castQualityModeProvider);
                        final selected =
                            qualityAsync.value ?? CastQualityMode.auto;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Qualité du Cast',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            DropdownButtonFormField<CastQualityMode>(
                              key: ValueKey(selected),
                              initialValue: selected,
                              isExpanded: true,
                              decoration: InputDecoration(
                                prefixIcon:
                                    const Icon(Icons.high_quality_rounded),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                isDense: true,
                              ),
                              items: CastQualityMode.values.map((mode) {
                                return DropdownMenuItem(
                                  value: mode,
                                  child: Text(mode.label),
                                );
                              }).toList(),
                              onChanged: busy || qualityAsync.isLoading
                                  ? null
                                  : (mode) {
                                      if (mode != null) {
                                        unawaited(
                                          qualityRef
                                              .read(castQualityModeProvider.notifier)
                                              .select(mode),
                                        );
                                      }
                                    },
                            ),
                            const SizedBox(height: 6),
                            Text(
                              selected.description,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFFB5BEC3),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    Consumer(
                      builder: (context, innerRef, _) {
                        final active = innerRef.watch(activeCastTweetProvider);
                        return active == null
                            ? const SizedBox.shrink()
                            : const CastVolumeControl();
                      },
                    ),
                    const SizedBox(height: 14),
                    StreamBuilder<List<GoogleCastDevice>>(
                      stream: GoogleCastDiscoveryManager.instance.devicesStream,
                      builder: (context, snapshot) {
                        final devices = snapshot.data ?? const <GoogleCastDevice>[];
                        if (devices.isEmpty) {
                          return const Padding(
                            padding: EdgeInsets.symmetric(vertical: 18),
                            child: Text(
                              'Aucun Chromecast trouvé. Vérifie le même Wi-Fi.',
                              style: TextStyle(color: Color(0xFFD0D8DD)),
                            ),
                          );
                        }
                        return ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: MediaQuery.sizeOf(context).height * 0.45,
                          ),
                          child: ListView(
                            shrinkWrap: true,
                            children: [
                              for (final device in devices)
                                ListTile(
                                  enabled: !busy,
                                  leading: const Icon(Icons.cast_connected_rounded),
                                  title: Text(device.friendlyName),
                                  subtitle: const Text('Lire la vidéo X'),
                                  onTap: () => castTo(device, diagnostic: false),
                                  trailing: IconButton(
                                    onPressed: busy
                                        ? null
                                        : () => castTo(device, diagnostic: true),
                                    tooltip: 'Tester avec une vidéo MP4 publique',
                                    icon: const Icon(Icons.science_outlined),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                    const Text(
                      'Le bouton fiole teste le Cast avec une vidéo publique. '
                      'Aucun compte X n’est nécessaire pour ce test.',
                      style: TextStyle(fontSize: 12, color: Color(0xFFB5BEC3)),
                    ),
                    Consumer(
                      builder: (context, innerRef, _) {
                        final active = innerRef.watch(activeCastTweetProvider);
                        if (active == null) return const SizedBox.shrink();
                        return TextButton.icon(
                          onPressed: () async {
                            await innerRef.read(activeCastTweetProvider.notifier).stop();
                            if (sheetContext.mounted) {
                              setSheetState(() {
                                message = 'Diffusion arrêtée.';
                                isError = false;
                              });
                            }
                          },
                          icon: const Icon(Icons.stop_circle_outlined),
                          label: const Text('Arrêter la diffusion'),
                        );
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isCastingThis = ref.watch(activeCastTweetProvider) == tweet.id;
    if (compact) {
      return IconButton.filledTonal(
        tooltip: isCastingThis ? 'Chromecast connecté' : 'Caster',
        onPressed: () => _openCastPicker(context),
        icon: Icon(isCastingThis ? Icons.cast_connected_rounded : Icons.cast_rounded,
          color: isCastingThis ? const Color(0xFF70F0CE) : Colors.white),
        style: IconButton.styleFrom(backgroundColor: const Color(0xD91B1E23)),
      );
    }
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: () => _openCastPicker(context),
      child: SizedBox(
        width: 60,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isCastingThis ? Icons.cast_connected_rounded : Icons.cast_rounded,
              color: isCastingThis ? const Color(0xFF70F0CE) : Colors.white,
              size: 32,
              shadows: const [Shadow(color: Colors.black, blurRadius: 4)],
            ),
            const SizedBox(height: 4),
            const Text(
              'Caster',
              style: TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
