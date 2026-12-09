import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/client/twitter_account.dart';
import '../../core/client/account_provider.dart';
import '../../core/client/twitter_client.dart';
import '../../core/client/public_x_client.dart';
import '../auth/login_screen.dart';
import '../../core/database/repository.dart';
import '../../core/models/tweet.dart';
import '../../core/navigation/navigation_provider.dart';
import '../feed/feed_provider.dart';
import '../feed/tiktok_feed_screen.dart';
import '../feed/local_video_reactions_provider.dart';
import '../cast/cast_video_button.dart';
import '../player/player_pool_provider.dart';
import '../player/video_ui_provider.dart';
import '../settings/settings_provider.dart';
import 'video_search_utils.dart';
import '../player/temporary_playback_failures.dart';
import '../diagnostics/privacy_diagnostics.dart';

/// Searches videos across X rather than searching only followed accounts.
/// The result screen reuses the main TikTok-style player and Cast controls.
class VideoSearchScreen extends ConsumerStatefulWidget {
  const VideoSearchScreen({super.key});

  @override
  ConsumerState<VideoSearchScreen> createState() => _VideoSearchScreenState();
}

class _VideoSearchScreenState extends ConsumerState<VideoSearchScreen> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _pageController = PageController();

  List<Tweet> _results = [];
  FeedSort _sort = FeedSort.trending;
  String _query = '';
  String? _error;
  int _index = 0;
  int _searchVersion = 0;
  bool _isLoading = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _usingCachedSearch = false;
  bool _poolScheduled = false;
  final _invalidDurationIds = <String>{};
  List<VideoSearchLane> _lanes = [];
  VideoSearchSeen _seen = VideoSearchSeen();
  bool _cacheTried = false;
  bool _broadened = false;
  bool _hadSourceFailure = false;
  bool _prefetchScheduled = false;
  int _emptyBatches = 0;
  Timer? _prefetchRetry;

  @override
  void initState() {
    super.initState();
    PrivacyDiagnostics.instance.record(DiagnosticEvent.searchOpened);
  }

  @override
  void dispose() {
    if (_isLoading || _loadingMore) {
      PrivacyDiagnostics.instance.record(DiagnosticEvent.searchCancelled);
    }
    _searchVersion++;
    _prefetchRetry?.cancel();
    _input.dispose();
    _focus.dispose();
    _pageController.dispose();
    super.dispose();
  }

  static const _reserveTarget = 8;
  static const _maxRequestsPerBatch = 5;

  void _resetSources(String text) {
    _lanes = videoSearchPlan(text,
        authenticated: TwitterAccount.hasAuthSession(ref.read(accountProvider)),
        top: _sort == FeedSort.trending || _sort == FeedSort.popular);
    _cacheTried = false;
    _hadSourceFailure = false;
    _emptyBatches = 0;
    _prefetchRetry?.cancel();
    _hasMore = _lanes.isNotEmpty;
  }

  bool get _pendingSources => _lanes.any((lane) => !lane.exhausted) || !_cacheTried;

  Future<void> _runSearch({bool more = false, bool retry = false}) async {
    if (more && (_isLoading || _loadingMore || (!_hasMore && !retry))) return;
    final text = more ? _query : normalizeVideoSearch(_input.text);
    if (!more) {
      if (_isLoading || _loadingMore) {
        PrivacyDiagnostics.instance.record(DiagnosticEvent.searchCancelled);
      }
      _searchVersion++;
      _seen = VideoSearchSeen();
      _invalidDurationIds.clear();
      _resetSources(text);
      if (text.isNotEmpty) _focus.unfocus();
      ref.read(videoUiHiddenProvider.notifier).show();
      if (_pageController.hasClients) _pageController.jumpToPage(0);
      setState(() {
        _query = text;
        _results = [];
        _index = 0;
        _isLoading = text.isNotEmpty;
        _loadingMore = false;
        _usingCachedSearch = false;
        _broadened = false;
        _error = null;
      });
      if (text.isEmpty) {
        _focus.requestFocus();
        return;
      }
    } else {
      _prefetchRetry?.cancel();
      if (retry && !_pendingSources) _resetSources(text);
      setState(() { _loadingMore = true; _error = null; });
    }

    final version = _searchVersion;
    final clock = Stopwatch()..start();
    final diagnostics = PrivacyDiagnostics.instance;
    diagnostics.record(more ? DiagnosticEvent.searchPageRequested : DiagnosticEvent.searchStarted);
    if (!more) diagnostics.record(DiagnosticEvent.searchQueryWords,
        resultCount: normalizeVideoSearch(text).split(' ').length);
    var requests = 0;
    var addedCount = 0;
    bool current() => mounted && version == _searchVersion;

    List<Tweet> accept(Iterable<Tweet> raw) {
      final reactions = ref.read(localVideoReactionsProvider).value;
      return _seen.add(raw.where((v) =>
          reactions?[v.id]?.value != -1 && !_invalidDurationIds.contains(v.id) && !temporaryPlaybackFailures.contains(v.id)));
    }

    void append(List<Tweet> videos, {bool cache = false, bool broadened = false}) {
      if (videos.isEmpty || !current()) return;
      final wasTail = _results.isNotEmpty && _index == _results.length;
      final tailIndex = _index;
      addedCount += videos.length;
      setState(() {
        _results = [..._results, ...videos];
        _usingCachedSearch = _usingCachedSearch || cache;
        _broadened = _broadened || broadened;
      });
      if (!cache) {
        unawaited(Repository.insertCachedMedia(videos).catchError((Object _) {}));
      }
      _warmupPlayers();
      if (wasTail) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!current() || _index != tailIndex || tailIndex >= _results.length) return;
          final video = _results[tailIndex];
          ref.read(activeCastTweetProvider.notifier).selectFromPhone(video, _results);
          unawaited(Repository.markMediaAsPlayed(video.id));
        });
      }
    }

    try {
      while (current() && requests < _maxRequestsPerBatch &&
          clock.elapsed < const Duration(seconds: 18)) {
        final next = _lanes.where((lane) => !lane.exhausted);
        if (next.isEmpty) break;
        final lane = next.first;
        final handle = RegExp(r'^@([A-Za-z0-9_]{1,15})$').firstMatch(lane.query)?.group(1);
        if ((!lane.publicSource && TwitterClient.nativeSearchCoolingDown) ||
            (lane.publicSource && handle == null && PublicXClient.searchCoolingDown)) {
          diagnostics.record(DiagnosticEvent.searchEndpointCooldown);
          lane.exhausted = true;
          _hadSourceFailure = true;
          continue;
        }
        requests++;
        if (lane.query != text && lane.cursor == null) {
          diagnostics.record(DiagnosticEvent.searchQueryBroadened);
        }
        try {
          final TweetResponse response;
          if (lane.publicSource) {
            final client = PublicXClient();
            response = await (handle != null
                ? client.userVideos(handle, cursor: lane.cursor, count: 30)
                : client.searchVideos(lane.query, cursor: lane.cursor, count: 30, top: lane.top))
                .timeout(const Duration(seconds: 8));
          } else {
            response = await ref.read(twitterClientProvider).fetchTrendingMedia(
              query: handle == null ? lane.query : 'from:$handle',
              sort: lane.top ? FeedSort.trending : FeedSort.latest,
              filters: const {MediaFilter.video}, cursor: lane.cursor,
              count: 30, timeoutSeconds: 7, reportErrors: true, interactive: true,
            ).timeout(const Duration(seconds: 8));
          }
          if (!current()) return;
          final prior = lane.cursor;
          lane.acceptCursor(response.cursorBottom);
          if (lane.exhausted) {
            diagnostics.record(DiagnosticEvent.searchCursorExhausted);
          }
          final videos = accept(response.tweets);
          if (lane.recordPageProgress(videos.length)) {
            diagnostics.record(DiagnosticEvent.searchLaneNoProgress);
          }
          if (response.tweets.length > videos.length) {
            diagnostics.record(DiagnosticEvent.searchCandidatesRejected,
                resultCount: response.tweets.length - videos.length);
          }
          diagnostics.record(videos.isEmpty
              ? DiagnosticEvent.searchPageFiltered : DiagnosticEvent.searchPageAdded,
              resultCount: videos.length);
          if (response.tweets.isEmpty) {
            diagnostics.record(lane.publicSource
                ? DiagnosticEvent.searchPublicEmpty : DiagnosticEvent.searchNativeEmpty);
          }
          append(videos, broadened: lane.query != text);
          // First display is quick. The reserve is filled in a separate batch.
          if (videos.isNotEmpty && (!more || addedCount >= _reserveTarget)) break;
          // Even an empty or duplicate-only page may have a NEW cursor.
          // Cursor ownership stays with the exact source/query/sort.
          if (prior != null && lane.cursor == prior) lane.exhausted = true;
        } catch (error) {
          if (!current()) return;
          _hadSourceFailure = true;
          lane.exhausted = true;
          diagnostics.record(lane.publicSource
              ? DiagnosticEvent.searchPublicUnavailable : DiagnosticEvent.searchNativeUnavailable);
          if (error is TimeoutException) diagnostics.record(DiagnosticEvent.searchTimeout);
          if (error is FormatException) diagnostics.record(DiagnosticEvent.searchInvalidResponse);
          // Do not repeatedly hit a rate-limited or unavailable public endpoint.
          if (lane.publicSource && PublicXClient.searchCoolingDown && handle == null) {
            for (final candidate in _lanes.where((v) => v.publicSource)) {
              candidate.exhausted = true;
            }
          }
        }
      }

      if (!current()) return;
      if (!_cacheTried && (addedCount == 0 || !_lanes.any((lane) => !lane.exhausted))) {
        _cacheTried = true;
        try {
          final cached = await _cachedSearch(text);
          if (!current()) return;
          final videos = accept(cached);
          if (videos.isNotEmpty) {
            diagnostics.record(DiagnosticEvent.searchCacheFallback);
            append(videos, cache: true);
          }
        } catch (_) {
          if (!current()) return;
          _hadSourceFailure = true;
        }
      }
      if (!current()) return;
      setState(() {
        _hasMore = _pendingSources;
        if (!_hasMore && _results.isEmpty && _hadSourceFailure) {
          _error = 'Sources en ligne indisponibles. Réessaie ou modifie les mots-clés.';
        }
      });
      diagnostics.record(addedCount > 0 ? DiagnosticEvent.searchFound
          : (_hadSourceFailure && !_hasMore && _results.isEmpty
              ? DiagnosticEvent.searchFailed : DiagnosticEvent.searchEmpty),
          resultCount: addedCount, durationMs: clock.elapsedMilliseconds);
      if (!_hasMore) diagnostics.record(DiagnosticEvent.searchPaginationExhausted);
    } catch (_) {
      if (!current()) return;
      _hadSourceFailure = true;
      setState(() { _hasMore = _pendingSources; });
      diagnostics.record(DiagnosticEvent.searchFailed, durationMs: clock.elapsedMilliseconds);
    } finally {
      if (current()) {
        setState(() { _isLoading = false; _loadingMore = false; });
        if (addedCount > 0) {
          _emptyBatches = 0;
          _schedulePrefetch();
        } else if (_hasMore && ++_emptyBatches <= 2 &&
            _results.length - _index <= _reserveTarget) {
          // Cross sparse result pages automatically, but stop after two
          // consecutive empty batches rather than loop against an outage.
          _prefetchRetry = Timer(const Duration(milliseconds: 350), () {
            if (current() && !_loadingMore && !_isLoading && _hasMore &&
                _results.length - _index <= _reserveTarget) {
              unawaited(_runSearch(more: true));
            }
          });
        }
      }
    }
  }

  Future<List<Tweet>> _cachedSearch(String text) async {
    final handle = RegExp(r'^@([A-Za-z0-9_]{1,15})$').firstMatch(text)?.group(1);
    if (handle != null) return Repository.getUserCachedMedia(handle, 200);
    if (!isPlainVideoSearch(text)) {
      return Repository.getHashtagCachedMedia(text, 200,
          filters: const {MediaFilter.video});
    }
    final words = significantVideoSearchWords(text);
    final anchors = [...words]..sort((a, b) => b.length.compareTo(a.length));
    final candidates = <String, Tweet>{};
    for (final anchor in anchors.take(4)) {
      final raw = await Repository.getHashtagCachedMedia(anchor, 200,
          filters: const {MediaFilter.video});
      for (final video in raw) { candidates[video.id] = video; }
    }
    final ranked = candidates.values.where((v) => cachedVideoSearchScore(v.text, text) > 0).toList()
      ..sort((a, b) => cachedVideoSearchScore(b.text, text).compareTo(cachedVideoSearchScore(a.text, text)));
    return ranked;
  }

  void _schedulePrefetch() {
    if (_prefetchScheduled || !_hasMore || _isLoading || _loadingMore ||
        _results.length - _index > _reserveTarget) return;
    _prefetchScheduled = true;
    final version = _searchVersion;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _prefetchScheduled = false;
      if (mounted && version == _searchVersion && _hasMore &&
          !_isLoading && !_loadingMore && _results.length - _index <= _reserveTarget) {
        unawaited(_runSearch(more: true));
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Widget _searchTail() {
    final loading = _isLoading || _loadingMore;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (loading) ...[
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            const Text('Recherche de nouvelles vidéos…'),
          ] else ...[
            Text(_hasMore ? 'D’autres résultats peuvent être disponibles.'
                : _hadSourceFailure ? 'Les sources disponibles ont été épuisées ou sont indisponibles.'
                : 'Tous les résultats disponibles ont été parcourus.',
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () {
                _emptyBatches = 0;
                unawaited(_runSearch(more: true, retry: !_hasMore));
              },
              icon: const Icon(Icons.refresh),
              label: Text(_hasMore ? 'Continuer la recherche' : 'Réessayer'),
            ),
          ],
        ]),
      ),
    );
  }

  void _removeInvalidVideo(String id) {
    if (!mounted) return;
    final index = _results.indexWhere((v) => v.id == id);
    if (index < 0 || index != _index) return;
    _invalidDurationIds.add(id);
    setState(() {
      _results.removeAt(index);
      _index = _results.isEmpty ? 0 : index.clamp(0, _results.length - 1).toInt();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_results.isNotEmpty && _pageController.hasClients) _pageController.jumpToPage(_index);
      _warmupPlayers();
      _schedulePrefetch();
    });
  }

  void _changePage(int next) {
    setState(() => _index = next);
    ref.read(videoUiHiddenProvider.notifier).show();

    if (next >= 0 && next < _results.length) {
      ref.read(activeCastTweetProvider.notifier).selectFromPhone(_results[next], _results);
      unawaited(Repository.markMediaAsPlayed(_results[next].id));
    }
    _warmupPlayers();
    _schedulePrefetch();
  }

  void _warmupPlayers() {
    if (_poolScheduled) return;
    _poolScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _poolScheduled = false;
      if (!mounted || _results.isEmpty) return;
      ref.read(castPlaylistProvider.notifier).setQueue(_results);
      final pool = ref.read(playerPoolProvider.notifier);
      final active = <String>{};
      for (int i = _index - 1; i <= _index + 3; i++) {
        if (i < 0 || i >= _results.length) continue;
        final tweet = _results[i];
        active.add(tweet.id);
        if (tweet.mediaUrls.isNotEmpty) {
          pool.warmup(tweet.id, tweet.mediaUrls.first);
        }
      }
      pool.cleanupExcept(active);
    });
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _connectToX() async {
    final connected = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
    if (!mounted || connected != true) return;
    if (_query.isNotEmpty) {
      unawaited(_runSearch());
    } else {
      setState(() => _error = null);
    }
  }

  void _setSort(FeedSort sort) {
    if (sort == _sort) return;
    setState(() => _sort = sort);
    if (_query.isNotEmpty) unawaited(_runSearch());
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(activeCastTweetProvider, (previous, next) {
      if (next == null || previous == next) return;
      final index = _results.indexWhere((v) => v.id == next);
      if (index >= 0 && _pageController.hasClients) {
        _pageController.jumpToPage(index);
        PrivacyDiagnostics.instance.record(DiagnosticEvent.castPhoneAligned);
      }
    });
    final hideUi = ref.watch(videoUiHiddenProvider);
    final account = ref.watch(accountProvider);
    final signedIn = TwitterAccount.hasAuthSession(account);
    final hasVideos = _results.isNotEmpty;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          if (hasVideos)
            Positioned.fill(
              child: PageView.builder(
                controller: _pageController,
                scrollDirection: Axis.vertical,
                itemCount: _results.length + 1,
                onPageChanged: _changePage,
                itemBuilder: (context, index) {
                  if (index >= _results.length) return KeyedSubtree(
                      key: const ValueKey('search-tail'), child: _searchTail());
                  final video = _results[index];
                  return TiktokFeedItem(
                  key: ValueKey(video.id),
                  tweet: video,
                  isVisible: index == _index,
                  requireLongVideo: true,
                  onLikeAdvance: () {
                    if (!mounted || index != _index || index >= _results.length ||
                        _results[index].id != video.id || !_pageController.hasClients) return;
                    _pageController.jumpToPage(index + 1);
                    _schedulePrefetch();
                  },
                  onInvalidDuration: () => _removeInvalidVideo(video.id),
                  onPlaybackError: () {
                    if (!mounted || index != _index || index >= _results.length || !_pageController.hasClients || _results[index].id != video.id) return;
                    _pageController.nextPage(duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
                  },
                  onDislike: () {
                    if (!mounted || index != _index || index >= _results.length || _results[index].id != video.id) return;
                    setState(() {
                      _results.removeAt(index);
                      _index = _results.isEmpty ? 0 : index.clamp(0, _results.length - 1).toInt();
                    });
                    if (_results.isNotEmpty && index >= _results.length) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted && _pageController.hasClients) {
                          _pageController.jumpToPage(_index);
                        }
                      });
                    }
                    _schedulePrefetch();
                    if (_index < _results.length) {
                      ref.read(activeCastTweetProvider.notifier).selectFromPhone(_results[_index], _results);
                    }
                    _warmupPlayers();
                  },
                );
                },
              ),
            )
          else
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: _query.isNotEmpty
                    ? _searchTail()
                    : _isLoading
                    ? const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 16),
                          Text('Recherche de vidéos sur X…'),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.ondemand_video_outlined,
                              color: Color(0xFF70F0CE), size: 56),
                          const SizedBox(height: 16),
                          const Text(
                            'Rechercher des vidéos',
                            style: TextStyle(
                                fontSize: 22, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Rechercher les vidéos de comptes publics, '
                            'même sans être abonné à ces comptes.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white70),
                          ),
                          if (!signedIn) ...[
                            const SizedBox(height: 16),
                            const Text(
                              'Recherche publique disponible sans connexion. '
                              'Connecte-toi pour tenter aussi la recherche X.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.orangeAccent),
                            ),
                            const SizedBox(height: 14),
                            FilledButton.icon(
                              onPressed: _connectToX,
                              icon: const Icon(Icons.login_rounded),
                              label: const Text('Se connecter à X'),
                            ),
                          ],
                          if (_query.isNotEmpty && _error == null) ...[
                            const SizedBox(height: 12),
                            Text(
                              'Aucune vidéo trouvée pour « ' + _query + ' ». '
                              'Essaie d’autres mots-clés.',
                              textAlign: TextAlign.center,
                            ),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: Colors.orangeAccent),
                            ),
                          ],
                        ],
                      ),
              ),
            ),
          if (_usingCachedSearch && !hideUi && hasVideos)
            Positioned(
              top: MediaQuery.paddingOf(context).top + 132,
              left: 14,
              child: const Chip(
                avatar: Icon(Icons.offline_bolt_outlined, size: 16),
                label: Text('Résultats du cache inclus'),
              ),
            ),
          if (_broadened && !hideUi && hasVideos && !_usingCachedSearch)
            Positioned(
              top: MediaQuery.paddingOf(context).top + 132,
              left: 14,
              child: const Chip(label: Text('Recherche élargie')),
            ),
          if (!hideUi)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(8, 8, 12, 12),
                  color: const Color(0xD9000000),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            tooltip: 'Retour au fil',
                            icon: const Icon(Icons.arrow_back_rounded),
                            onPressed: () {
                              ref.read(videoUiHiddenProvider.notifier).show();
                              ref.read(navigationProvider.notifier).back();
                            },
                          ),
                          Expanded(
                            child: TextField(
                              controller: _input,
                              focusNode: _focus,
                              autofocus: true,
                              textInputAction: TextInputAction.search,
                              decoration: InputDecoration(
                                hintText: 'Vidéos, mots-clés, #hashtag…',
                                prefixIcon: const Icon(Icons.search),
                                filled: true,
                                fillColor: const Color(0xFF23282A),
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                              onSubmitted: (_) => unawaited(_runSearch()),
                            ),
                          ),
                          IconButton.filledTonal(
                            tooltip: 'Lancer la recherche',
                            onPressed: () => unawaited(_runSearch()),
                            icon: const Icon(Icons.search_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: const Text('Populaires'),
                            selected: _sort == FeedSort.trending,
                            onSelected: (v) {
                              if (v) _setSort(FeedSort.trending);
                            },
                          ),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: const Text('Récentes'),
                            selected: _sort == FeedSort.latest,
                            onSelected: (v) {
                              if (v) _setSort(FeedSort.latest);
                            },
                          ),
                          if (hasVideos) ...[
                            const Spacer(),
                            Text(
                              (_index + 1).clamp(1, _results.length).toString() +
                                  ' / ' +
                                  _results.length.toString(),
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (hasVideos && (_isLoading || _loadingMore))
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: LinearProgressIndicator(minHeight: 2),
            ),
          if (hasVideos && _error != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 18,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.orangeAccent),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
