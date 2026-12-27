import 'dart:convert';
import 'dart:io';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xflow/features/diagnostics/privacy_diagnostics.dart';
import 'package:xflow/features/update/app_update_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late String storagePath;
  late int now;
  late PrivacyDiagnostics recorder;

  setUp(() {
    now = 1700000000000;
    storagePath = '${Directory.systemTemp.createTempSync('twit_diag_test_').path}/diag.db';
    recorder = PrivacyDiagnostics.forTest(
      () => now,
      storagePath: storagePath,
      eventLimit: 20,
      appVersion: '0.42.1',
      appBuildNumber: '43',
    );
  });
  tearDown(() => recorder.dispose());

  Map<String, dynamic> report() =>
      jsonDecode(recorder.snapshot()) as Map<String, dynamic>;

  test('automatic recording without starting a session', () {
    recorder.record(DiagnosticEvent.searchStarted);
    expect(recorder.isRecording, true);
    expect(report()['event_count'], 1);
    expect(report()['app_version'], '0.42.1');
    expect(report()['app_build_number'], '43');
  });

  test('export loads installed application version and build metadata', () async {
    final channel = const MethodChannel('fr.twittervideo.client/updates');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => call.method == 'getInstalledVersion'
            ? {'name': '9.8.7', 'code': 654}
            : null);
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    final installed = PrivacyDiagnostics.forTest(() => now, storagePath: storagePath);
    try {
      await installed.initialize();
      final data = jsonDecode(installed.snapshot()) as Map<String, dynamic>;
      expect(data['app_version'], '9.8.7');
      expect(data['app_build_number'], '654');
    } finally {
      installed.dispose();
    }
  });

  test('metadata failure exports explicit unknown values without throwing', () async {
    final installed = PrivacyDiagnostics.forTest(
      () => now,
      storagePath: storagePath,
      appVersion: 'unknown',
      appBuildNumber: 'unknown',
      versionLoader: () async => throw StateError('metadata unavailable'),
    );
    try {
      await installed.initialize();
      final data = jsonDecode(installed.snapshot()) as Map<String, dynamic>;
      expect(data['app_version'], 'unknown');
      expect(data['app_build_number'], 'unknown');
    } finally {
      installed.dispose();
    }
  });

  test('version loading does not depend on diagnostics storage', () async {
    final installed = PrivacyDiagnostics.forTest(
      () => now,
      storagePath: '/missing-parent/diag.db',
      appVersion: 'unknown',
      appBuildNumber: 'unknown',
      versionLoader: () async => const InstalledAppVersion('9.8.7', 654),
    );
    try {
      await installed.initialize();
      final data = jsonDecode(installed.snapshot()) as Map<String, dynamic>;
      expect(data['app_version'], '9.8.7');
      expect(data['app_build_number'], '654');
    } finally {
      installed.dispose();
    }
  });

  test('download refreshes application metadata before taking the snapshot', () async {
    var metadataVersion = const InstalledAppVersion('1.0.0', 1);
    final installed = PrivacyDiagnostics.forTest(
      () => now,
      storagePath: storagePath,
      versionLoader: () async => metadataVersion,
    );
    try {
      await installed.initialize();
      metadataVersion = const InstalledAppVersion('2.0.0', 2);
      String? exported;
      await installed.downloadAndClear((report) async {
        exported = report;
        return 'Downloads/report.json';
      });
      final data = jsonDecode(exported!) as Map<String, dynamic>;
      expect(data['app_version'], '2.0.0');
      expect(data['app_build_number'], '2');
    } finally {
      installed.dispose();
    }
  });

  test('exports up to seven days using relative timestamps', () {
    recorder.record(DiagnosticEvent.videoPlaybackFailed);
    now += 1000;
    recorder.record(DiagnosticEvent.tabVideos);
    now += PrivacyDiagnostics.windowMs - 1000;
    recorder.record(DiagnosticEvent.searchFound, resultCount: 17);
    now += 1000;
    final data = report();
    expect(data['elapsed_seconds'], 604800);
    expect(data['window_seconds'], 604800);
    expect(data['summary'].containsKey('videoPlaybackFailed'), false);
    expect(data['timeline'][0]['elapsed_ms'], 0);
    expect(data['timeline'][1]['elapsed_ms'], PrivacyDiagnostics.windowMs - 1000);
    expect(data['timeline'][1]['count_bucket'], 'five_to_nineteen');
  });

  test('export does not stop or clear recording; erase resumes automatically', () async {
    recorder.record(DiagnosticEvent.videoLiked);
    expect(report()['event_count'], 1);
    recorder.record(DiagnosticEvent.videoAdvanced);
    expect(report()['event_count'], 2);
    await recorder.erase();
    expect(report()['event_count'], 0);
    recorder.record(DiagnosticEvent.tabLiked);
    expect(report()['summary']['tabLiked'], 1);
  });

  test('bounded journal keeps the newest events', () {
    recorder.record(DiagnosticEvent.videoPlaybackFailed);
    for (var i = 0; i < 20; i++) {
      recorder.record(DiagnosticEvent.videoAdvanced);
    }
    final data = report();
    expect(data['event_count'], 20);
    expect(data['events_dropped_due_to_limit'], 1);
    expect(data['summary'].containsKey('videoPlaybackFailed'), false);
  });

  test('typed anonymous entries only; no absolute timestamps', () {
    recorder.record(DiagnosticEvent.videoPlaybackStarted, durationMs: 732);
    recorder.record(DiagnosticEvent.feedReserveSample, resultCount: 27);
    final data = report();
    expect(data['timeline'][0]['duration_bucket'], '250ms_to_1s');
    expect(data['timeline'][1]['count_bucket'], 'twenty_plus');
    for (final e in data['timeline']) {
      expect((e as Map).keys, everyElement(isIn({
        'elapsed_ms', 'event', 'count_bucket', 'duration_bucket'
      })));
    }
    final raw = recorder.snapshot();
    expect(raw.contains(now.toString()), false);
    for (final value in (data['privacy'] as Map).values) {
      expect(value, false);
    }
  });

  test('only HTTP events accept an actual HTTP status code', () {
    recorder.record(DiagnosticEvent.searchHttpOther, httpStatus: 404);
    recorder.record(DiagnosticEvent.searchHttpUnavailable, httpStatus: 503);
    recorder.record(DiagnosticEvent.searchHttpOther, httpStatus: 123456);
    recorder.record(DiagnosticEvent.videoLiked, httpStatus: 200);
    final timeline = report()['timeline'] as List;
    expect(timeline[0]['http_status'], 404);
    expect(timeline[1]['http_status'], 503);
    expect(timeline[2].containsKey('http_status'), false);
    expect(timeline[3].containsKey('http_status'), false);
  });

  test('recent events survive a restart but expired ones do not', () async {
    SharedPreferences.setMockInitialValues({});
    await recorder.initialize();
    recorder.record(DiagnosticEvent.videoPlaybackFailed);
    now += 200000;
    recorder.record(DiagnosticEvent.videoAdvanced);
    await recorder.flush();
    now += PrivacyDiagnostics.windowMs - 100000;
    final restarted = PrivacyDiagnostics.forTest(() => now, storagePath: storagePath, eventLimit: 20);
    try {
      await restarted.initialize();
      final data = jsonDecode(restarted.snapshot()) as Map<String, dynamic>;
      expect(data['event_count'], 1);
      expect(data['summary']['videoAdvanced'], 1);
      expect(data['summary'].containsKey('videoPlaybackFailed'), false);
      await restarted.erase();
    } finally {
      restarted.dispose();
    }
  });

  test('legacy journal is migrated once without exposing absolute timestamps', () async {
    SharedPreferences.setMockInitialValues({
      'anonymous_diagnostic_rolling_v1': jsonEncode([
        {'t': now - 1000, 'event': 'videoLiked'},
        {'t': now - 500, 'event': 'searchHttpOther', 'http_status': 404},
      ]),
    });
    await recorder.initialize();
    expect(recorder.eventCount, 2);
    expect(report()['timeline'][1]['http_status'], 404);
    expect(recorder.snapshot().contains((now - 1000).toString()), false);
    final restarted = PrivacyDiagnostics.forTest(() => now, storagePath: storagePath, eventLimit: 20);
    try {
      await restarted.initialize();
      expect(restarted.eventCount, 2);
    } finally { restarted.dispose(); }
  });

  test('events older than five minutes survive restart and export', () async {
    SharedPreferences.setMockInitialValues({});
    await recorder.initialize();
    recorder.record(DiagnosticEvent.videoSwipeLike);
    now += const Duration(hours: 12).inMilliseconds;
    recorder.record(DiagnosticEvent.videoSwipeDislike);
    await recorder.flush();
    final restarted = PrivacyDiagnostics.forTest(() => now, storagePath: storagePath, eventLimit: 20);
    try {
      await restarted.initialize();
      expect(restarted.eventCount, 2);
      expect(jsonDecode(restarted.snapshot())['elapsed_seconds'], 43200);
    } finally { restarted.dispose(); }
  });

  test('download consumes only saved events and preserves concurrent events', () async {
    recorder.record(DiagnosticEvent.tabVideos);
    final location = await recorder.downloadAndClear((report) async {
      expect(jsonDecode(report)['event_count'], 1);
      recorder.record(DiagnosticEvent.tabLiked);
      return 'Downloads/twit-vid-anonyme.json';
    });
    expect(location, contains('twit-vid-anonyme.json'));
    expect(report()['event_count'], 1);
    expect(report()['summary']['tabLiked'], 1);
  });

  test('successful export clears persistent storage across restart', () async {
    SharedPreferences.setMockInitialValues({});
    await recorder.initialize();
    recorder.record(DiagnosticEvent.tabVideos);
    await recorder.flush();
    await recorder.downloadAndClear((_) async => 'Downloads/report.json');
    final restarted = PrivacyDiagnostics.forTest(() => now, storagePath: storagePath, eventLimit: 20);
    try {
      await restarted.initialize();
      expect(restarted.eventCount, 0);
    } finally {
      restarted.dispose();
    }
  });

  test('failed download retains all events', () async {
    recorder.record(DiagnosticEvent.tabVideos);
    await expectLater(recorder.downloadAndClear((_) async {
      throw StateError('disk full');
    }), throwsStateError);
    expect(report()['event_count'], 1);
  });

  test('idle journal ages out even without new events', () {
    recorder.record(DiagnosticEvent.videoAdvanced);
    now += PrivacyDiagnostics.windowMs + 1;
    expect(report()['event_count'], 0);
  });
}
