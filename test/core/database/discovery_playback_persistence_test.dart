import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:xflow/core/database/repository.dart';
import 'package:xflow/core/models/tweet.dart';

Tweet recommended(String id, String caption) => Tweet(
  id: id, text: caption, userHandle: '@discovered',
  mediaUrls: ['https://video.twimg.com/$id.mp4'],
  mediaKey: id, isVideo: true, durationMs: 30000,
);

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('first viewed recommendation is cached and never proposed again',
      () async {
    final db = await Repository.database;
    await db.delete(tableCachedMedia);
    final first = recommended('1900000000000008101', '#Nature');
    final second = recommended('1900000000000008102', '#Cyclisme');
    // The initial personalized recommendation is not cached yet.
    await Repository.markMediaAsPlayed(first.id, video: first);
    await Repository.insertCachedMedia([second]);

    final viewed = await Repository.getViewedVideoIds();
    expect(viewed, contains(first.id));
    expect(viewed, isNot(contains(second.id)));

    final newCandidates = await Repository.getCachedMediaCandidates(
      10, avoidWatchedContent: true,
      allowedHandles: null,
    );
    expect(newCandidates.map((v) => v.id), isNot(contains(first.id)));
    expect(newCandidates.map((v) => v.id), contains(second.id));
  });

  test('meaningfully watched but not marked played must also stay excluded',
      () async {
    final db = await Repository.database;
    await db.delete(tableCachedMedia);
    final viewed = recommended('1900000000000008201', '#Sport');
    final fresh = recommended('1900000000000008202', '#Nature');
    await Repository.insertCachedMedia([viewed, fresh]);
    await Repository.recordMeaningfulVideoWatch(viewed);
    final candidates = await Repository.getCachedMediaCandidates(
      10, avoidWatchedContent: true,
      allowedHandles: null,
    );
    expect(candidates.map((v) => v.id), isNot(contains(viewed.id)));
    expect(candidates.map((v) => v.id), contains(fresh.id));
  });

  test('recent views survive age and size cleanup and rediscovery by media key', () async {
    final db = await Repository.database;
    await db.delete(tableCachedMedia);
    final old = recommended('older', 'Old post').copyWith(
      createdAt:DateTime.now().subtract(const Duration(days:8)));
    await Repository.markMediaAsPlayed(old.id, video:old);
    await Repository.recordMeaningfulVideoWatch(old, watchedSeconds:14);
    await Repository.pruneCachedMedia();
    expect((await Repository.getMeaningfullyWatchedVideos()).single.id,old.id);
    await Repository.pruneCachedMedia(threshold:0);
    expect(await Repository.getCachedMediaCount(), 0);
    expect(await Repository.getViewedVideoIds(), contains(old.id));
    await Repository.insertCachedMedia([old, old.copyWith(id:'reposted')]);
    expect(await Repository.getUnplayedCachedMedia(10), isEmpty);
    expect(await Repository.getCachedMediaCandidates(10, avoidWatchedContent:false), hasLength(2));
    await Repository.purgeSeenMetadata();
    expect(await Repository.getViewedVideoIds(), isNot(contains(old.id)));
  });

  test('schema 14 history migrates without removing saved media', () async {
    final db = await openDatabase(inMemoryDatabasePath, singleInstance:false);
    addTearDown(db.close);
    await db.execute('CREATE TABLE cached_media(id TEXT PRIMARY KEY, media_key TEXT, '
        'last_played_at INTEGER, played_count INTEGER, duration_watched INTEGER)');
    await db.execute("INSERT INTO cached_media VALUES ('a','m',123,0,14), ('b',NULL,0,0,0)");
    await Repository.migrateViewHistory(db);
    expect((await db.query(tableViewHistory)).single['id'],'a');
    expect(await db.query(tableCachedMedia), hasLength(2));
  });
}
