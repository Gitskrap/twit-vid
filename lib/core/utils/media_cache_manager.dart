import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

class CustomMediaCacheManager {
  static const key = 'customMediaCacheData';
  static final _repo = JsonCacheInfoRepository(databaseName: key);
  static final _ready = _repo.open();
  static final _instance = _MediaCache(Config(
    key, stalePeriod: const Duration(days: 7), maxNrOfCacheObjects: 200,
    repo: _repo, fileService: HttpFileService(),
  ));
  static int _limit = 250 * 1024 * 1024;
  static bool _running = false;
  static bool _pending = false;

  static CacheManager getInstance() => _instance;

  static void setLimitMB(int megabytes) {
    _limit = megabytes * 1024 * 1024;
    unawaited(_trim());
  }

  static Future<void> _trim() async {
    _pending = true;
    if (_running) return;
    _running = true;
    try {
      while (_pending) {
        _pending = false;
        final base = p.join((await getTemporaryDirectory()).path, key);
        if (!await Directory(base).exists()) continue;
        final manager = getInstance();
        await _ready;
        final entries = <CacheFileSize>[];
        for (final item in await _repo.getAllObjects()) {
          final path = p.normalize(p.join(base, item.relativePath));
          if (!p.isWithin(base, path)) continue;
          final info = await FileStat.stat(path);
          if (info.type == FileSystemEntityType.file) {
            entries.add(CacheFileSize(item.key, info.size, item.touched ?? info.modified));
          }
        }
        for (final key in cacheKeysToEvict(entries, _limit)) {
          await manager.removeFile(key);
        }
      }
    } catch (_) {
      debugPrint('Media cache maintenance deferred');
    } finally {
      _running = false;
    }
  }

  static Future<int> getCacheSize() async {
    try {
      final tempDir = await getTemporaryDirectory();

      // flutter_cache_manager typically stores files in a directory named after the key.
      // On some platforms/versions, it might be inside 'libCachedImageData' or 'flutter_cache_manager'.
      final possiblePaths = {
        p.join(tempDir.path, key),
        p.join(tempDir.path, 'libCachedImageData', key),
        p.join(tempDir.path, 'flutter_cache_manager', key),
      };

      int totalSize = 0;
      final processedFiles = <String>{};

      for (final path in possiblePaths) {
        final dir = Directory(path);
        if (await dir.exists()) {
          await for (var entity
              in dir.list(recursive: true, followLinks: false)) {
            if (entity is File && !processedFiles.contains(entity.path)) {
              totalSize += await entity.length();
              processedFiles.add(entity.path);
            }
          }
        }
      }
      return totalSize;
    } catch (e) {
      debugPrint('Error calculating cache size: $e');
      return 0;
    }
  }

  static Future<void> clearCache() async {
    try {
      await getInstance().emptyCache();
    } catch (e) {
      debugPrint('Error clearing physical cache: $e');
    }
  }
}

class _MediaCache extends CacheManager {
  _MediaCache(super.config);

  @override
  Stream<FileResponse> getFileStream(String url, {String? key,
      Map<String, String>? headers, bool withProgress = false}) {
    return super.getFileStream(url, key: key, headers: headers, withProgress: withProgress)
        .map((event) {
      if (event is FileInfo && event.source == FileSource.Online) {
        unawaited(CustomMediaCacheManager._trim());
      }
      return event;
    });
  }
}

class CacheFileSize {
  const CacheFileSize(this.key, this.bytes, this.touched);
  final String key;
  final int bytes;
  final DateTime touched;
}

List<String> cacheKeysToEvict(List<CacheFileSize> entries, int limitBytes) {
  var total = entries.fold<int>(0, (n, f) => n + f.bytes);
  if (total <= limitBytes) return [];
  final oldest = entries.toList()..sort((a, b) => a.touched.compareTo(b.touched));
  final keys = <String>[];
  for (final file in oldest) {
    if (total <= limitBytes) break;
    total -= file.bytes;
    keys.add(file.key);
  }
  return keys;
}
