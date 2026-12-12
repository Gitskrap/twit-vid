import 'package:flutter_test/flutter_test.dart';
import 'package:xflow/core/utils/media_cache_manager.dart';

void main() {
  test('oldest files evicted by bytes, even below the object cap', () {
    final files = [CacheFileSize('b', 60, DateTime(2026, 2)),
      CacheFileSize('a', 20, DateTime(2026)), CacheFileSize('c', 35, DateTime(2026, 3))];
    expect(cacheKeysToEvict(files, 115), isEmpty);
    expect(cacheKeysToEvict(files, 95), ['a']);
    expect(cacheKeysToEvict(files, 90), ['a', 'b']);
    expect(cacheKeysToEvict(files, 10), ['a', 'b', 'c']);
  });
}
