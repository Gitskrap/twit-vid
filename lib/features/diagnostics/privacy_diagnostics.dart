import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../update/app_update_service.dart';

/// A deliberately closed vocabulary: callers cannot pass video IDs, account
/// names, URLs, hashtags, query text, exception messages or other strings.
/// This is independent of AppLogger (which may contain private raw X data).
enum DiagnosticEvent {
  tabVideos,
  tabSubscriptions,
  tabHashtags,
  tabLiked,
  searchOpened,
  searchStarted,
  searchFound,
  searchEmpty,
  searchCacheFallback,
  searchFailed,
  hashtagOpened,
  hashtagLoaded,
  hashtagEmpty,
  hashtagFailed,
  videoAdvanced,
  videoDisliked,
  videoLiked,
  videoSwipeLike,
  videoSwipeDislike,
  dislikeAdvanceRequested,
  dislikeAdvanceConfirmed,
  dislikeAdvanceNoNext,
  videoPlaybackCompleted,
  videoPlaybackRetry,
  videoPlaybackStarted,
  videoStartupTimeout,
  videoPlayerStreamError,
  videoAdvanceWaitingForReserve,
  feedReserveSample,
  videoPlaybackFailed,
  videoSkippedTooShort,
  videoDurationUnknown,
  feedInitialLoad,
  feedRefreshStarted,
  feedRefreshCompleted,
  feedLoadMoreStarted,
  feedLoadMoreCompleted,
  feedLoadEmpty,
  feedLoadFailed,
  feedRefreshCoalesced,
  feedNoFreshCandidates,
  feedLoadCooldown,
  feedRepeatedCandidatesFiltered,
  castPickerOpened,
  castPlayStarted,
  castPlaySucceeded,
  castPlayFailed,
  castVideoFinished,
  castAutoNextStarted,
  castAutoNextSucceeded,
  castAutoNextEmpty,
  castAutoNextFailed,
  castDisconnected,
  castStopped,
  castSeekCommand,
  castPlayPauseCommand,
  castControlFailed,
  castPhoneSelection,
  castPhoneSelectionFailed,
  castPhoneAligned,
  castKeepAliveStarted,
  castKeepAliveFailed,
  castNativeStop,
  castBackgrounded,
  castResumed,
  castBackgroundAutoNext,
  searchEndpointCooldown,
  discoveryNativeFailed,
  discoveryNativeCooldown,
  discoveryPublicCooldown,
  videoPreloadTooShort,
  feedDistinctAuthors,
  discoveryDistinctAuthors,
  feedCacheRefill,
  feedReserveEmpty,
  searchCancelled,
  searchTimeout,
  searchQueryWords,
  searchCandidatesRejected,
  searchPageRequested,
  searchPageFiltered,
  searchPageAdded,
  searchCursorExhausted,
  searchQueryBroadened,
  searchPaginationExhausted,
  searchLaneNoProgress,
  searchTimelineInstructions,
  searchTimelineTweetCandidates,
  searchTimelineDecodeRejected,
  searchTimelineCursorOnly,
  searchOperationEmptyFallback,
  videoTemporaryQuarantine,
  audioMuted,
  audioUnmuted,
  audioApplyFailed,
  searchNativeUnavailable,
  searchNativeEmpty,
  searchPublicUnavailable,
  searchPublicEmpty,
  searchHttpAuth,
  searchHttpRateLimit,
  searchHttpUnavailable,
  searchHttpOther,
  searchInvalidResponse,
  searchNetworkError,
  discoveryNativeEmpty,
  discoveryPublicUnavailable,
  discoveryTopicCount,
  discoveryCandidatesRejected,
  discoveryRejectedDuration,
  discoveryRejectedAuthor,
  discoveryRejectedDuplicate,
  discoveryRejectedFeedback,
  discoveryProfileFallback,
  discoveryCacheFallback,
  feedReserveAtTarget,
  feedReserveBelowTarget,
  feedRequestTimeout,
  updateCheckStarted,
  updateCheckCompleted,
  updateCheckFailed,
}

/// Only an event enum, aggregate count/duration and validated HTTP status are accepted. An event
/// cannot encode a user-visible item identity, even as a hashed identifier.
class DiagnosticEntry {
  const DiagnosticEntry({
    required this.elapsedMs,
    this.sequence = 0,
    required this.event,
    this.countBucket,
    this.durationBucket,
    this.httpStatus,
  });

  final int elapsedMs;
  final int sequence;
  final DiagnosticEvent event;
  final String? countBucket;
  final String? durationBucket;
  final int? httpStatus;

  Map<String, Object> toJson() => {
    'elapsed_ms': elapsedMs,
    'event': event.name,
    if (countBucket != null) 'count_bucket': countBucket!,
    if (durationBucket != null) 'duration_bucket': durationBucket!,
    if (httpStatus != null) 'http_status': httpStatus!,
  };
}

String countBucket(int count) {
  if (count <= 0) return 'zero';
  if (count < 5) return 'one_to_four';
  if (count < 20) return 'five_to_nineteen';
  return 'twenty_plus';
}

String durationBucket(int ms) {
  if (ms < 250) return 'under_250ms';
  if (ms < 1000) return '250ms_to_1s';
  if (ms < 3000) return '1s_to_3s';
  if (ms < 6000) return '3s_to_6s';
  return '6s_plus';
}

/// Rolling local-only journal. The private storage uses timestamps to
/// recover recent events after a restart; exports contain relative time only.
class PrivacyDiagnostics extends ChangeNotifier {
  PrivacyDiagnostics._({
    int Function()? clock,
    this.storagePath,
    int? eventLimit,
    Future<InstalledAppVersion> Function()? versionLoader,
    this.appVersion = 'unknown',
    this.appBuildNumber = 'unknown',
    this.metadataTimeout = const Duration(seconds: 2),
  }) : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
       _eventLimit = eventLimit ?? maxEvents,
       _versionLoader = versionLoader ?? _loadInstalledVersion,
       _startedAt = (clock ?? (() => DateTime.now().millisecondsSinceEpoch))();

  static final PrivacyDiagnostics instance = PrivacyDiagnostics._();

  @visibleForTesting
  factory PrivacyDiagnostics.forTest(
    int Function() clock, {
    String? storagePath,
    int? eventLimit,
    Future<InstalledAppVersion> Function()? versionLoader,
    String appVersion = 'unknown',
    String appBuildNumber = 'unknown',
    Duration metadataTimeout = const Duration(milliseconds: 50),
  }) => PrivacyDiagnostics._(
    clock: clock,
    storagePath: storagePath,
    eventLimit: eventLimit,
    versionLoader: versionLoader,
    appVersion: appVersion,
    appBuildNumber: appBuildNumber,
    metadataTimeout: metadataTimeout,
  );

  static const int maxEvents = 100000;
  static const int windowMs = 7 * 24 * 60 * 60 * 1000;
  static const _legacyKey = 'anonymous_diagnostic_rolling_v1';
  final int Function() _clock;
  final String? storagePath;
  final int _eventLimit;
  final Future<InstalledAppVersion> Function() _versionLoader;
  final Duration metadataTimeout;
  String appVersion;
  String appBuildNumber;
  int _startedAt;
  int _sequence = 0;
  int _discardThrough = 0;
  int _dropped = 0;
  final _entries = ListQueue<DiagnosticEntry>();
  final _pending = ListQueue<DiagnosticEntry>();
  Database? _db;
  Timer? _maintenance;
  Timer? _pendingWrite;
  Future<void> _writeTail = Future<void>.value();
  bool _exporting = false;
  int _eraseGeneration = 0;
  int _exportThrough = 0;
  int _exportEvicted = 0;
  bool _disposed = false;

  /// Save a snapshot, then delete only the entries present in that snapshot.
  /// Events arriving during Android export remain for the next download.
  Future<String> downloadAndClear(Future<String> Function(String) save) async {
    if (_exporting) throw StateError('Export already running');
    _exporting = true;
    final eraseGeneration = _eraseGeneration;
    try {
      _prune(_clock());
      final events = List<DiagnosticEntry>.from(_entries);
      final through = _sequence;
      final dropped = _dropped;
      final capturedAt = _clock();
      final origin = _snapshotOrigin(capturedAt);
      _exportThrough = through;
      _exportEvicted = 0;
      await loadInstalledAppVersion();
      final location = await save(_snapshot(events, dropped, capturedAt, origin));
      if (location.isEmpty) throw StateError('Download not confirmed');
      _discardThrough = through > _discardThrough ? through : _discardThrough;
      _entries.removeWhere((e) => e.sequence <= through);
      _pending.removeWhere((e) => e.sequence <= through);
      if (_eraseGeneration == eraseGeneration) {
        _dropped = (_dropped - dropped - _exportEvicted).clamp(0, _dropped).toInt();
        _startedAt = capturedAt;
      }
      if (!_disposed) notifyListeners();
      await flush();
      return location;
    } catch (_) {
      if (_eraseGeneration == eraseGeneration) {
        _exportThrough = 0;
        _exportEvicted = 0;
        await _persistDropped();
      }
      rethrow;
    } finally {
      _exportThrough = 0;
      _exportEvicted = 0;
      _exporting = false;
    }
  }

  /// Persist the corrected loss counter after a failed save. Evictions can
  /// still happen while this write is in flight, so repeat until the written
  /// value matches memory; the regular timer handles anything after that.
  Future<void> _persistDropped() async {
    for (var pass = 0; pass < 8; pass++) {
      final observed = _dropped;
      await flush();
      if (_dropped == observed) return;
    }
  }

  bool get isRecording => true;
  int get eventCount { _prune(_clock()); return _entries.length; }
  int get droppedEvents => _dropped;

  DiagnosticEntry? _decode(Map row, int sequence, int now) {
    final time = row['t'];
    final name = row['event'];
    if (time is! int || time < now - windowMs || time > now) return null;
    final matches = DiagnosticEvent.values.where((e) => e.name == name);
    if (matches.isEmpty) return null;
    final count = row['count_bucket'];
    final duration = row['duration_bucket'];
    return DiagnosticEntry(
      elapsedMs: time, sequence: sequence, event: matches.first,
      httpStatus: validDiagnosticHttpStatus(matches.first, row['http_status']),
      countBucket: const {'zero', 'one_to_four', 'five_to_nineteen',
        'twenty_plus'}.contains(count) ? count as String : null,
      durationBucket: const {'under_250ms', '250ms_to_1s', '1s_to_3s',
        '3s_to_6s', '6s_plus'}.contains(duration) ? duration as String : null,
    );
  }

  Map<String, Object?> _storageRow(DiagnosticEntry e) => {
    'id': e.sequence, 't': e.elapsedMs, 'event': e.event.name,
    'count_bucket': e.countBucket, 'duration_bucket': e.durationBucket,
    'http_status': e.httpStatus,
  };

  Future<void> initialize() async {
    if (_db != null || _disposed) return;
    await loadInstalledAppVersion();
    try {
      final path = storagePath ?? '${await getDatabasesPath()}/anonymous_diagnostics_v2.db';
      final db = await openDatabase(path, version: 1, singleInstance: false,
        onCreate: (db, _) async {
          await db.execute('CREATE TABLE events (id INTEGER PRIMARY KEY, t INTEGER NOT NULL, event TEXT NOT NULL, count_bucket TEXT, duration_bucket TEXT, http_status INTEGER)');
          await db.execute('CREATE INDEX event_time ON events(t)');
          await db.execute('CREATE TABLE meta (k TEXT PRIMARY KEY, v INTEGER NOT NULL)');
        });
      _db = db;
      final now = _clock();
      final meta = {for (final row in await db.query('meta')) row['k']: row['v']};
      _sequence = (meta['sequence'] as int?) ?? 0;
      _dropped = (meta['dropped'] as int?) ?? 0;
      // Retention and event cap are enforced before loading, even after a crash.
      await db.delete('events', where: 't < ? OR t > ?', whereArgs: [now - windowMs, now]);
      final rows = await db.query('events', orderBy: 'id DESC', limit: _eventLimit);
      final recovered = <DiagnosticEntry>[];
      for (final row in rows.reversed) {
        final id = row['id'] as int;
        if (id > _sequence) _sequence = id;
        final e = _decode(row, id, now);
        if (e != null) recovered.add(e);
      }
      final early = _entries.toList();
      _entries.clear();
      _pending.clear();
      _entries.addAll(recovered);
      // One-time migration, transactional with the persisted migration marker.
      if (meta['migrated'] != 1) {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_legacyKey);
        Object? data;
        try { if (raw != null) data = jsonDecode(raw); } catch (_) {}
        if (data is List) {
          for (final row in data) {
            if (row is! Map) continue;
            final e = _decode(row, ++_sequence, now);
            if (e != null) { _entries.add(e); _pending.add(e); }
          }
        }
        await db.transaction((tx) async {
          final batch = tx.batch();
          for (final e in _pending) { batch.insert('events', _storageRow(e), conflictAlgorithm: ConflictAlgorithm.replace); }
          batch.insert('meta', {'k':'migrated','v':1}, conflictAlgorithm: ConflictAlgorithm.replace);
          batch.insert('meta', {'k':'sequence','v':_sequence}, conflictAlgorithm: ConflictAlgorithm.replace);
          await batch.commit(noResult: true);
        });
        _pending.clear();
        await prefs.remove(_legacyKey);
      }
      for (final e in early) {
        final entry = DiagnosticEntry(sequence: ++_sequence, elapsedMs: e.elapsedMs, event: e.event,
            countBucket: e.countBucket, durationBucket: e.durationBucket, httpStatus: e.httpStatus);
        _entries.add(entry); _pending.add(entry);
      }
      if (_entries.isNotEmpty) _startedAt = _entries.first.elapsedMs;
      if (rows.isNotEmpty) _discardThrough = (rows.last['id'] as int) - 1;
      _prune(now);
      _trim();
      await flush();
      if (_disposed) return;
      _maintenance = Timer.periodic(const Duration(seconds: 30), (_) {
        final removed = _prune(_clock());
        if (removed || _pending.isNotEmpty) unawaited(flush());
        if (removed && !_disposed) notifyListeners();
      });
    } catch (_) {
      // A diagnostics failure must never prevent the application opening.
    }
  }

  Future<void> loadInstalledAppVersion() async {
    appVersion = 'unknown';
    appBuildNumber = 'unknown';
    try {
      final installed = await _versionLoader().timeout(metadataTimeout);
      appVersion = installed.name;
      appBuildNumber = installed.code.toString();
    } catch (_) {
      // Unknown metadata is explicit and must not block diagnostics startup.
    }
    if (!_disposed) notifyListeners();
  }

  void _discardFirst({bool capacity = false}) {
    final removed = _entries.removeFirst();
    if (removed.sequence > _discardThrough) _discardThrough = removed.sequence;
    if (capacity) {
      _dropped++;
      if (_exporting && removed.sequence <= _exportThrough) _exportEvicted++;
    }
  }

  void _trim() {
    while (_entries.length > _eventLimit) { _discardFirst(capacity: true); }
    while (_pending.isNotEmpty && _pending.first.sequence <= _discardThrough) {
      _pending.removeFirst();
    }
  }

  bool _prune(int now) {
    final cutoff = now - windowMs;
    var changed = false;
    while (_entries.isNotEmpty && _entries.first.elapsedMs < cutoff) {
      _discardFirst(); changed = true;
    }
    if (changed) {
      _pending.removeWhere((e) => e.sequence <= _discardThrough);
      _scheduleWrite();
    }
    return changed;
  }

  void _scheduleWrite() {
    if (_db == null || _disposed || _pendingWrite?.isActive == true) return;
    _pendingWrite = Timer(const Duration(seconds: 1), () => unawaited(flush()));
  }

  Future<void> flush() async {
    _pendingWrite?.cancel();
    _pendingWrite = null;
    final db = _db;
    if (db == null || _disposed) return;
    _writeTail = _writeTail.then((_) async {
      _prune(_clock());
      final through = _discardThrough;
      final sequence = _sequence;
      final dropped = _dropped;
      final pending = _pending.toList();
      try {
        await db.transaction((tx) async {
          final batch = tx.batch();
          if (through > 0) batch.delete('events', where: 'id <= ?', whereArgs: [through]);
          for (final e in pending) {
            if (e.sequence > through) batch.insert('events', _storageRow(e), conflictAlgorithm: ConflictAlgorithm.replace);
          }
          batch.insert('meta', {'k':'sequence','v':sequence}, conflictAlgorithm: ConflictAlgorithm.replace);
          batch.insert('meta', {'k':'dropped','v':dropped}, conflictAlgorithm: ConflictAlgorithm.replace);
          await batch.commit(noResult: true);
        });
        while (_pending.isNotEmpty && _pending.first.sequence <= sequence) {
          _pending.removeFirst();
        }
      } catch (_) {
        // Retain pending events in memory for the next batched flush.
      }
    });
    await _writeTail;
  }

  void record(DiagnosticEvent event, {int? resultCount, int? durationMs, int? httpStatus}) {
    if (_disposed) return;
    final now = _clock();
    _prune(now);
    final entry = DiagnosticEntry(sequence: ++_sequence, elapsedMs: now, event: event,
      countBucket: resultCount == null ? null : countBucket(resultCount),
      durationBucket: durationMs == null ? null : durationBucket(durationMs),
      httpStatus: validDiagnosticHttpStatus(event, httpStatus));
    _entries.addLast(entry);
    _pending.addLast(entry);
    if (_entries.length > _eventLimit) _trim();
    _scheduleWrite();
    notifyListeners();
  }

  /// Export only relative timestamps, never the private database or its IDs.
  String snapshot() {
    final now = _clock();
    _prune(now);
    return _snapshot(
      List<DiagnosticEntry>.from(_entries),
      _dropped,
      now,
      _snapshotOrigin(now),
    );
  }

  int _snapshotOrigin(int now) =>
      now - windowMs > _startedAt ? now - windowMs : _startedAt;

  String _snapshot(
    List<DiagnosticEntry> entries,
    int dropped,
    int now,
    int origin,
  ) {
    final totals = <String, int>{};
    for (final entry in entries) {
      totals.update(entry.event.name, (v) => v + 1, ifAbsent: () => 1);
    }
    return jsonEncode({
      'format': 'twit_vid_anonymous_diagnostics_v1',
      'app_version': appVersion,
      'app_build_number': appBuildNumber,
      'window_seconds': windowMs ~/ 1000,
      'elapsed_seconds': ((now - origin).clamp(0, windowMs)) ~/ 1000,
      'event_count': entries.length,
      'events_dropped_due_to_limit': dropped,
      'privacy': {
        'content_identifiers_included': false,
        'account_names_included': false,
        'subscriptions_included': false,
        'hashtags_included': false,
        'search_terms_included': false,
        'urls_included': false,
        'raw_errors_included': false,
        'absolute_timestamps_included': false,
      },
      'summary': totals,
      'timeline': [
        for (final entry in entries)
          {...entry.toJson(), 'elapsed_ms': (entry.elapsedMs - origin).clamp(0, windowMs)}
      ],
    });
  }

  Future<void> erase() async {
    _eraseGeneration++;
    _discardThrough = _sequence;
    _entries.clear();
    _pending.clear();
    _dropped = 0;
    _startedAt = _clock();
    if (!_disposed) notifyListeners();
    await flush();
  }

  @override
  void dispose() {
    _disposed = true;
    _maintenance?.cancel();
    _pendingWrite?.cancel();
    final db = _db;
    _db = null;
    if (db != null) unawaited(_writeTail.then((_) => db.close()));
    super.dispose();
  }
}

Future<InstalledAppVersion> _loadInstalledVersion() =>
    AppUpdateService().getInstalledVersion();

int? validDiagnosticHttpStatus(DiagnosticEvent event, Object? status) =>
    const {DiagnosticEvent.searchHttpAuth, DiagnosticEvent.searchHttpRateLimit,
      DiagnosticEvent.searchHttpUnavailable, DiagnosticEvent.searchHttpOther}.contains(event) &&
      status is int && status >= 100 && status <= 599 ? status : null;

/// Record only numeric HTTP status and fixed category. No error message,
/// request path, account, query or payload may enter the diagnostic journal.
void recordSearchHttpStatus(int status) {
  final event = switch (status) {
    401 || 403 => DiagnosticEvent.searchHttpAuth,
    429 => DiagnosticEvent.searchHttpRateLimit,
    500 || 502 || 503 || 504 => DiagnosticEvent.searchHttpUnavailable,
    _ => DiagnosticEvent.searchHttpOther,
  };
  PrivacyDiagnostics.instance.record(event, httpStatus: status);
}
