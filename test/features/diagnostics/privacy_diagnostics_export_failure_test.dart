import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:sqflite_common/src/factory_mixin.dart';
import 'package:sqflite_common_ffi/src/database_factory_ffi_io.dart';
import 'package:sqflite_common_ffi/src/method_call.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:xflow/features/diagnostics/privacy_diagnostics.dart';
import 'package:xflow/features/update/app_update_service.dart';

class _GatedFactory with SqfliteDatabaseFactoryMixin {
  _GatedFactory(this.invoke);
  final Future<dynamic> Function(String method, [Object? arguments]) invoke;
  final batchStarted = Completer<void>();
  final releaseBatch = Completer<void>();
  var gate = false;

  bool _isTargetBatch(Object? arguments) {
    if (arguments is! Map) return false;
    final operations = arguments['operations'];
    if (operations is! List) return false;
    for (final operation in operations) {
      if (operation is! Map) continue;
      final args = operation['arguments'];
      if (operation['sql'] != 'INSERT OR REPLACE INTO meta (k, v) VALUES (?, ?)') continue;
      if (args is List && args.length == 2 && args[0] == 'dropped' && args[1] == 1) return true;
    }
    return false;
  }

  @override
  Future<T> invokeMethod<T>(String method, [Object? arguments]) async {
    if (method == 'batch' && gate && _isTargetBatch(arguments)) {
      gate = false;
      batchStarted.complete();
      await releaseBatch.future;
    }
    return await invoke(method, arguments) as T;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  final delegate = databaseFactoryFfi;
  late _GatedFactory factory;
  late Directory dir;
  late String path;
  late PrivacyDiagnostics installed;
  var disposed = false;
  var now = 1700000000000;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('twit_vid_flush_race_');
    factory = _GatedFactory((method, [arguments]) {
      if (method == 'getDatabasesPath') return Future.value(dir.path);
      return ffiMethodCallHandleNoIsolate(FfiMethodCall(method, arguments));
    });
    databaseFactory = factory;
    path = '${dir.path}/diag.db';
    installed = PrivacyDiagnostics.forTest(
      () => now,
      storagePath: path,
      eventLimit: 2,
      versionLoader: () async => const InstalledAppVersion('1.0.0', 1),
    );
    disposed = false;
  });

  tearDown(() async {
    if (!factory.releaseBatch.isCompleted) factory.releaseBatch.complete();
    if (!disposed) installed.dispose();
    databaseFactory = delegate;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('eviction during catch flush is persisted', () async {
    await installed.initialize();
    installed.record(DiagnosticEvent.tabVideos);
    installed.record(DiagnosticEvent.tabSubscriptions);
    await installed.flush();
    final saveStarted = Completer<void>();
    final failSave = Completer<void>();
    Object? exportError;
    var exportFinished = false;
    final export = installed.downloadAndClear((_) async {
      saveStarted.complete();
      await failSave.future;
      throw StateError('disk full');
    });
    export.then((_) {}, onError: (Object error) { exportError = error; })
      .whenComplete(() { exportFinished = true; });
    await saveStarted.future;
    installed.record(DiagnosticEvent.tabHashtags);
    failSave.complete();
    factory.gate = true;
    await factory.batchStarted.future.timeout(const Duration(seconds: 3));
    expect(exportFinished, false);
    expect(installed.droppedEvents, 1);
    installed.record(DiagnosticEvent.searchStarted);
    expect(installed.droppedEvents, 2);
    await Future<void>.delayed(Duration.zero);
    factory.releaseBatch.complete();
    await export.then((_) {}, onError: (Object _) {}).timeout(const Duration(seconds: 3));
    expect(exportError, isA<StateError>());
    expect(installed.droppedEvents, 2);
    installed.dispose();
    disposed = true;
    databaseFactory = delegate;
    final restarted = PrivacyDiagnostics.forTest(
      () => now,
      storagePath: path,
      eventLimit: 2,
      versionLoader: () async => const InstalledAppVersion('1.0.0', 1),
    );
    try {
      await restarted.initialize();
      final report = jsonDecode(restarted.snapshot()) as Map<String, dynamic>;
      expect(report['events_dropped_due_to_limit'], 2);
      expect(report['event_count'], 2);
      expect(report['summary'], {'tabHashtags': 1, 'searchStarted': 1});
    } finally {
      restarted.dispose();
    }
  });
}
