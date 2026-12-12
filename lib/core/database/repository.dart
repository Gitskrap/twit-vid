import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'entities.dart';
import '../models/tweet.dart';
import '../models/local_video_reaction.dart';
import '../../features/settings/settings_provider.dart';

const String tableAccounts = 'accounts';
const String tableSubscriptions = 'subscriptions';
const String tableCachedMedia = 'cached_media';
const String tableHashtags = 'hashtags';
const String tableBlockedHashtags = 'blocked_hashtags';
const String tableViewHistory = 'view_history';
const String tableLocalReactions = 'local_video_reactions';

class Repository {
  static Database? _database;

  static Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  static Future<Database> _initDatabase() async {
    String path;
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      path = inMemoryDatabasePath;
    } else {
      path = join(await getDatabasesPath(), 'xflow.db');
    }
    return await openDatabase(
      path,
      version: 15,
      onCreate: (db, version) async {
        await db.execute(
          'CREATE TABLE $tableAccounts (id TEXT PRIMARY KEY, screen_name TEXT, rest_id TEXT, auth_header TEXT)',
        );
        await db.execute(
          'CREATE TABLE $tableSubscriptions (id TEXT PRIMARY KEY, screen_name TEXT, name TEXT, profile_image_url TEXT, description TEXT, followers_count INTEGER, following_count INTEGER)',
        );
        await db.execute(
          'CREATE TABLE $tableHashtags (tag TEXT PRIMARY KEY, added_at INTEGER)',
        );
        await db.execute(
          'CREATE TABLE $tableBlockedHashtags (tag TEXT PRIMARY KEY, added_at INTEGER)',
        );
        await db.execute('''
          CREATE TABLE $tableCachedMedia (
            id TEXT PRIMARY KEY,
            text TEXT,
            user_handle TEXT,
            user_avatar_url TEXT,
            media_key TEXT,
            media_urls TEXT,
            thumbnail_url TEXT,
            is_video INTEGER,
            created_at INTEGER,
            favorite_count INTEGER,
            reply_count INTEGER,
            is_liked INTEGER,
            played_count INTEGER DEFAULT 0,
            last_played_at INTEGER,
            duration_watched INTEGER DEFAULT 0,
            last_suggested_at INTEGER,
            retrieved_via TEXT,
            duration_ms INTEGER
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_discovery_lookup ON $tableCachedMedia (played_count, created_at DESC)',
        );
        await db.execute(
          'CREATE INDEX idx_media_key ON $tableCachedMedia (media_key)',
        );
        await db.execute(
          'CREATE INDEX idx_suggested ON $tableCachedMedia (last_suggested_at)',
        );
        await db.execute('''
          CREATE TABLE $tableLocalReactions (
            video_id TEXT PRIMARY KEY,
            reaction INTEGER NOT NULL CHECK (reaction IN (-1, 1)),
            caption TEXT NOT NULL,
            author TEXT NOT NULL,
            updated_at INTEGER NOT NULL
          )
        ''');
        await migrateViewHistory(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db
              .execute('ALTER TABLE $tableAccounts ADD COLUMN rest_id TEXT');
        }
        if (oldVersion < 3) {
          await db.execute(
            'CREATE TABLE IF NOT EXISTS $tableSubscriptions (id TEXT PRIMARY KEY, screen_name TEXT, name TEXT, profile_image_url TEXT)',
          );
        }
        if (oldVersion < 4) {
          await db.execute(
              'ALTER TABLE $tableSubscriptions ADD COLUMN description TEXT');
          await db.execute(
              'ALTER TABLE $tableSubscriptions ADD COLUMN followers_count INTEGER');
          await db.execute(
              'ALTER TABLE $tableSubscriptions ADD COLUMN following_count INTEGER');
        }
        if (oldVersion < 5) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS $tableCachedMedia (
              id TEXT PRIMARY KEY,
              text TEXT,
              user_handle TEXT,
              user_avatar_url TEXT,
              media_urls TEXT,
              thumbnail_url TEXT,
              is_video INTEGER,
              created_at INTEGER,
              played_count INTEGER DEFAULT 0,
              last_played_at INTEGER,
              duration_watched INTEGER DEFAULT 0
            )
          ''');
        }
        if (oldVersion < 6) {
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_discovery_lookup ON $tableCachedMedia (played_count, created_at DESC)',
          );
        }
        if (oldVersion < 7) {
          await db.execute(
              'ALTER TABLE $tableCachedMedia ADD COLUMN media_key TEXT');
          await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_media_key ON $tableCachedMedia (media_key)');
        }
        if (oldVersion < 8) {
          await db.execute(
            'CREATE TABLE IF NOT EXISTS $tableHashtags (tag TEXT PRIMARY KEY, added_at INTEGER)',
          );
        }
        if (oldVersion < 9) {
          await db.execute(
              'ALTER TABLE $tableCachedMedia ADD COLUMN last_suggested_at INTEGER');
          await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_suggested ON $tableCachedMedia (last_suggested_at)');
        }
        if (oldVersion < 10) {
          // Nullable columns: NULL means the value has never been retrieved.
          await db.execute(
            'ALTER TABLE $tableCachedMedia ADD COLUMN favorite_count INTEGER');
          await db.execute(
            'ALTER TABLE $tableCachedMedia ADD COLUMN reply_count INTEGER');
          await db.execute(
            'ALTER TABLE $tableCachedMedia ADD COLUMN is_liked INTEGER');
        }
        if (oldVersion < 11) {
          await db.execute(
            'ALTER TABLE $tableCachedMedia ADD COLUMN retrieved_via TEXT');
        }
        if (oldVersion < 12) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS $tableLocalReactions (
              video_id TEXT PRIMARY KEY,
              reaction INTEGER NOT NULL CHECK (reaction IN (-1, 1)),
              caption TEXT NOT NULL,
              author TEXT NOT NULL,
              updated_at INTEGER NOT NULL
            )
          ''');
        }
        if (oldVersion < 13) {
          await db.execute(
              'ALTER TABLE $tableCachedMedia ADD COLUMN duration_ms INTEGER');
        }
        if (oldVersion < 14) {
          await db.execute(
            'CREATE TABLE IF NOT EXISTS $tableBlockedHashtags '
            '(tag TEXT PRIMARY KEY, added_at INTEGER)',
          );
        }
        if (oldVersion < 15) await migrateViewHistory(db);
      },
    );
  }

  /// Keep the compact viewing index even when we evict the downloaded
  /// metadata. SQLite runs upgrades and creation inside a transaction.
  static Future<void> migrateViewHistory(Database db) async {
    await db.execute("""
      CREATE TABLE IF NOT EXISTS $tableViewHistory (
        id TEXT PRIMARY KEY, media_key TEXT, last_viewed INTEGER NOT NULL
      )
    """);
    await db.execute('CREATE INDEX IF NOT EXISTS idx_history_key ON $tableViewHistory(media_key)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_history_time ON $tableViewHistory(last_viewed DESC)');
    await db.execute("""
      INSERT OR IGNORE INTO $tableViewHistory(id, media_key, last_viewed)
      SELECT id, NULLIF(media_key, ''), COALESCE(last_played_at, 0)
      FROM $tableCachedMedia WHERE played_count > 0 OR duration_watched >= 7
    """);
    await db.execute("""
      CREATE TRIGGER IF NOT EXISTS remember_view
      AFTER UPDATE OF played_count, duration_watched ON $tableCachedMedia
      WHEN NEW.played_count > 0 OR NEW.duration_watched >= 7
      BEGIN
        INSERT OR REPLACE INTO $tableViewHistory(id, media_key, last_viewed)
        VALUES(NEW.id, COALESCE(NULLIF(NEW.media_key, ''),
            (SELECT media_key FROM $tableViewHistory WHERE id = NEW.id)),
            COALESCE(NEW.last_played_at, 0));
      END
    """);
  }

  /// Independent local preferences, intentionally unrelated to X favourites.
  static Future<Map<String, LocalVideoReaction>>
      getLocalVideoReactions() async {
    final db = await database;
    final rows = await db.query(tableLocalReactions);
    return {
      for (final row in rows)
        row['video_id'] as String: LocalVideoReaction(
          videoId: row['video_id'] as String,
          value: row['reaction'] as int,
          caption: row['caption'] as String,
          author: row['author'] as String,
          updatedAtMs: row['updated_at'] as int?,
        ),
    };
  }

  static Future<void> setLocalVideoReaction(Tweet tweet, int reaction) async {
    if (reaction != -1 && reaction != 0 && reaction != 1) {
      throw ArgumentError.value(reaction, 'reaction');
    }
    final db = await database;
    if (reaction == 0) {
      await db.delete(tableLocalReactions,
          where: 'video_id = ?', whereArgs: [tweet.id]);
      return;
    }
    if (reaction == 1 && tweet.isVideo && tweet.mediaUrls.isNotEmpty) {
      await insertCachedMedia([tweet]);
    }
    await db.insert(
      tableLocalReactions,
      {
        'video_id': tweet.id,
        'reaction': reaction,
        'caption': tweet.text,
        'author': tweet.userHandle,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Keep even older likes whose media was removed by an earlier cache purge.
  /// A missing media row becomes a recoverable entry, not a lost preference.
  static Future<List<Tweet>> getLikedVideos() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT c.*, r.video_id AS saved_id, r.caption AS saved_caption,
             r.author AS saved_author
      FROM $tableLocalReactions r
      LEFT JOIN $tableCachedMedia c ON c.id = r.video_id
      WHERE r.reaction = 1 AND (c.id IS NULL OR c.is_video = 1)
      ORDER BY r.updated_at DESC, r.rowid DESC
    ''');
    return rows.map((row) => Tweet(
      id: row['saved_id'] as String,
      text: (row['text'] ?? row['saved_caption']) as String,
      userHandle: (row['user_handle'] ?? row['saved_author']) as String,
      userAvatarUrl: row['user_avatar_url'] as String?,
      mediaKey: row['media_key'] as String?,
      mediaUrls: row['media_urls'] == null ? const <String>[] :
          List<String>.from(jsonDecode(row['media_urls'] as String)),
      thumbnailUrl: row['thumbnail_url'] as String?,
      durationMs: row['duration_ms'] as int?,
      isVideo: true,
      retrievedVia: row['retrieved_via'] as String?,
      favoriteCount: row['favorite_count'] as int? ?? 0,
      replyCount: row['reply_count'] as int? ?? 0,
      favoriteCountKnown: row['favorite_count'] != null,
      replyCountKnown: row['reply_count'] != null,
      isLiked: row['is_liked'] == 1,
      isLikedKnown: row['is_liked'] != null,
      createdAt: row['created_at'] == null ? null :
          DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    )).toList();
  }

  static Future<void> clearLocalVideoReactions() async {
    final db = await database;
    await db.delete(tableLocalReactions);
  }

  static Future<void> addHashtag(String tag) async {
    final db = await database;
    await db.insert(
      tableHashtags,
      {'tag': tag, 'added_at': DateTime.now().millisecondsSinceEpoch},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<List<String>> getHashtags() async {
    final db = await database;
    final List<Map<String, dynamic>> maps =
        await db.query(tableHashtags, orderBy: 'added_at DESC');
    return List.generate(maps.length, (i) => maps[i]['tag'] as String);
  }

  static Future<void> deleteHashtag(String tag) async {
    final db = await database;
    await db.delete(tableHashtags, where: 'tag = ?', whereArgs: [tag]);
  }

  /// Blacklist is independent from followed hashtags and survives upgrades.
  /// A tag is stored in normalized lowercase form without the leading #.
  static Future<List<String>> getBlockedHashtags() async {
    final db = await database;
    final rows = await db.query(tableBlockedHashtags,
        orderBy: 'added_at DESC');
    return rows.map((row) => row['tag'] as String).toList();
  }

  static Future<void> addBlockedHashtag(String tag) async {
    final db = await database;
    await db.insert(tableBlockedHashtags, {
      'tag': tag,
      'added_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Future<void> removeBlockedHashtag(String tag) async {
    final db = await database;
    await db.delete(tableBlockedHashtags,
        where: 'tag = ?', whereArgs: [tag]);
  }

  static Future<void> insertAccount(Account account) async {
    final db = await database;
    // Keep one saved X session per handle when the user reconnects.
    await db.delete(tableAccounts,
      where: 'LOWER(screen_name) = LOWER(?) AND id <> ?',
      whereArgs: [account.screenName, account.id]);
    await db.insert(
      tableAccounts,
      account.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<List<Account>> getAccounts() async {
    final db = await database;
    final maps = await db.query(tableAccounts, orderBy: 'rowid DESC');
    return maps.map(Account.fromMap).toList();
  }

  static Future<void> deleteAccount(String id) async {
    final db = await database;
    await db.delete(tableAccounts, where: 'id = ?', whereArgs: [id]);
  }

  static Future<void> insertSubscription(Subscription sub) async {
    final db = await database;
    await db.insert(
      tableSubscriptions,
      sub.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<void> insertSubscriptions(List<Subscription> subs) async {
    final db = await database;
    final batch = db.batch();
    for (var sub in subs) {
      batch.insert(tableSubscriptions, sub.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  static Future<List<Subscription>> getSubscriptions() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(tableSubscriptions);
    return List.generate(maps.length, (i) {
      return Subscription.fromMap(maps[i]);
    });
  }

  static Future<void> clearSubscriptions() async {
    final db = await database;
    await db.delete(tableSubscriptions);
  }

  static Future<void> insertCachedMedia(List<Tweet> tweets) async {
    final db = await database;
    final batch = db.batch();
    for (var tweet in tweets) {
      batch.insert(
        tableCachedMedia,
        {
          'id': tweet.id,
          'text': tweet.text,
          'user_handle': tweet.userHandle,
          'user_avatar_url': tweet.userAvatarUrl,
          'media_key': tweet.mediaKey,
          'media_urls': jsonEncode(tweet.mediaUrls),
          'thumbnail_url': tweet.thumbnailUrl,
          'retrieved_via': tweet.retrievedVia,
          'duration_ms': tweet.durationMs,
          'is_video': tweet.isVideo ? 1 : 0,
          'created_at': tweet.createdAt?.millisecondsSinceEpoch,
          'favorite_count': tweet.favoriteCountKnown ? tweet.favoriteCount : null,
          'reply_count': tweet.replyCountKnown ? tweet.replyCount : null,
          'is_liked': tweet.isLikedKnown ? (tweet.isLiked ? 1 : 0) : null,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      // Update only newly retrieved metadata. Keep played_count, history and
      // any reliable previously cached metric if X omitted it this time.
      final updates = <String, Object?>{};
      if (tweet.isVideo && tweet.mediaUrls.isNotEmpty) {
        updates['media_urls'] = jsonEncode(tweet.mediaUrls);
        if (tweet.mediaKey?.isNotEmpty == true) updates['media_key'] = tweet.mediaKey;
        if (tweet.thumbnailUrl != null) updates['thumbnail_url'] = tweet.thumbnailUrl;
      }
      if (tweet.retrievedVia != null) {
        updates['retrieved_via'] = tweet.retrievedVia;
      }
      if (tweet.durationMs != null && tweet.durationMs! > 0) {
        updates['duration_ms'] = tweet.durationMs;
      }
      if (tweet.favoriteCountKnown) {
        updates['favorite_count'] = tweet.favoriteCount;
      }
      if (tweet.replyCountKnown) {
        updates['reply_count'] = tweet.replyCount;
      }
      if (tweet.isLikedKnown) {
        updates['is_liked'] = tweet.isLiked ? 1 : 0;
      }
      if (tweet.createdAt != null) {
        updates['created_at'] = tweet.createdAt!.millisecondsSinceEpoch;
      }
      if (updates.isNotEmpty) {
        batch.update(
          tableCachedMedia,
          updates,
          where: 'id = ?',
          whereArgs: [tweet.id],
        );
      }
    }
    await batch.commit(noResult: true);
  }

  static Future<List<Tweet>> getUnplayedCachedMedia(int limit,
      {Set<MediaFilter>? filters, Set<String>? allowedHandles,
      Set<String> excludeIds = const {}}) async {
    if (allowedHandles != null && allowedHandles.isEmpty) return [];
    final db = await database;

    // Use a subquery to exclude any tweets whose media_key has been played elsewhere
    String whereClause = 'played_count = 0 AND (duration_watched IS NULL OR duration_watched < 7)';
    if (allowedHandles != null || (filters?.length == 1 && filters!.contains(MediaFilter.video))) {
      whereClause += ' AND (duration_ms IS NULL OR duration_ms > 15000)';
    }
    whereClause +=
        ' AND NOT EXISTS (SELECT 1 FROM $tableViewHistory h WHERE h.id = $tableCachedMedia.id)'
        ' AND NOT EXISTS (SELECT 1 FROM $tableViewHistory h WHERE h.media_key = $tableCachedMedia.media_key)';

    List<dynamic> whereArgs = [];
    if (allowedHandles != null) {
      whereClause += " AND LOWER(REPLACE(user_handle, '@', '')) IN "
          "(${List.filled(allowedHandles.length, '?').join(',')})";
      whereArgs.addAll(allowedHandles);
    }

    if (filters != null && filters.isNotEmpty) {
      final conditions = <String>[];
      for (final filter in filters) {
        switch (filter) {
          case MediaFilter.video:
            conditions.add('is_video = 1');
            break;
          case MediaFilter.image:
            conditions.add('(media_urls != "[]" AND is_video = 0)');
            break;
          case MediaFilter.text:
            conditions.add('media_urls = "[]"');
            break;
        }
      }
      if (conditions.isNotEmpty) {
        whereClause += ' AND (${conditions.join(' OR ')})';
      }
    }

    final rows = await db.query(
      tableCachedMedia,
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'last_suggested_at ASC',
      limit: limit * 2 + excludeIds.length.clamp(0, 2000).toInt(),
    );

    if (rows.isEmpty) return [];

    final maps = rows.where((row) => !excludeIds.contains(row['id'])).take(limit * 2).toList();
    final results = List.generate(maps.length, (i) {
      return Tweet(
        id: maps[i]['id'] as String,
        text: maps[i]['text'] as String,
        userHandle: maps[i]['user_handle'] as String,
        userAvatarUrl: maps[i]['user_avatar_url'] as String?,
        mediaKey: maps[i]['media_key'] as String?,
        mediaUrls:
            List<String>.from(jsonDecode(maps[i]['media_urls'] as String)),
        thumbnailUrl: maps[i]['thumbnail_url'] as String?,
        retrievedVia: maps[i]['retrieved_via'] as String?,
        durationMs: maps[i]['duration_ms'] as int?,
        isVideo: (maps[i]['is_video'] as int) == 1,
        favoriteCount: (maps[i]['favorite_count'] as int?) ?? 0,
        replyCount: (maps[i]['reply_count'] as int?) ?? 0,
        isLiked: maps[i]['is_liked'] == 1,
        favoriteCountKnown: maps[i]['favorite_count'] != null,
        replyCountKnown: maps[i]['reply_count'] != null,
        isLikedKnown: maps[i]['is_liked'] != null,
        createdAt: maps[i]['created_at'] != null
            ? DateTime.fromMillisecondsSinceEpoch(maps[i]['created_at'] as int)
            : null,
      );
    });

    final selected = (results..shuffle()).take(limit).toList();
    await markAsSuggested(selected.map((t) => t.id).toList());
    return selected;
  }

  static Future<List<Tweet>> getCachedMediaCandidates(
    int limit, {
    required bool avoidWatchedContent,
    Set<MediaFilter>? filters,
    Set<String>? allowedHandles,
    Set<String> excludeIds = const {},
  }) async {
    if (allowedHandles != null && allowedHandles.isEmpty) return [];
    if (avoidWatchedContent) {
      return getUnplayedCachedMedia(limit,
          filters: filters, allowedHandles: allowedHandles, excludeIds: excludeIds);
    }

    final db = await database;
    String? whereClause;
    List<dynamic>? whereArgs;
    if (allowedHandles != null) {
      whereClause = "LOWER(REPLACE(user_handle, '@', '')) IN "
          "(${List.filled(allowedHandles.length, '?').join(',')})";
      whereArgs = allowedHandles.toList();
    }

    if (filters != null && filters.isNotEmpty) {
      final conditions = <String>[];
      for (final filter in filters) {
        switch (filter) {
          case MediaFilter.video:
            conditions.add('is_video = 1');
            break;
          case MediaFilter.image:
            conditions.add('(media_urls != "[]" AND is_video = 0)');
            break;
          case MediaFilter.text:
            conditions.add('media_urls = "[]"');
            break;
        }
      }
      if (conditions.isNotEmpty) {
        final filterClause = '(${conditions.join(' OR ')})';
        whereClause = whereClause == null
            ? filterClause
            : '$whereClause AND $filterClause';
      }
    }

    // Only the home feed supplies allowedHandles; leave other views intact.
    if (allowedHandles != null) {
      whereClause = whereClause == null
          ? '(duration_ms IS NULL OR duration_ms > 15000)'
          : '$whereClause AND (duration_ms IS NULL OR duration_ms > 15000)';
    }
    final rows = await db.query(
      tableCachedMedia,
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'last_suggested_at ASC',
      limit: limit * 2 + excludeIds.length.clamp(0, 2000).toInt(), // Fetch more to allow for shuffling
    );

    final maps = rows.where((row) => !excludeIds.contains(row['id'])).take(limit * 2).toList();
    final results = List.generate(maps.length, (i) {
      return Tweet(
        id: maps[i]['id'] as String,
        text: maps[i]['text'] as String,
        userHandle: maps[i]['user_handle'] as String,
        userAvatarUrl: maps[i]['user_avatar_url'] as String?,
        mediaKey: maps[i]['media_key'] as String?,
        mediaUrls:
            List<String>.from(jsonDecode(maps[i]['media_urls'] as String)),
        thumbnailUrl: maps[i]['thumbnail_url'] as String?,
        retrievedVia: maps[i]['retrieved_via'] as String?,
        durationMs: maps[i]['duration_ms'] as int?,
        isVideo: (maps[i]['is_video'] as int) == 1,
        favoriteCount: (maps[i]['favorite_count'] as int?) ?? 0,
        replyCount: (maps[i]['reply_count'] as int?) ?? 0,
        isLiked: maps[i]['is_liked'] == 1,
        favoriteCountKnown: maps[i]['favorite_count'] != null,
        replyCountKnown: maps[i]['reply_count'] != null,
        isLikedKnown: maps[i]['is_liked'] != null,
        createdAt: maps[i]['created_at'] != null
            ? DateTime.fromMillisecondsSinceEpoch(maps[i]['created_at'] as int)
            : null,
      );
    });

    final selected = (results..shuffle()).take(limit).toList();
    await markAsSuggested(selected.map((t) => t.id).toList());
    return selected;
  }

  static Future<void> markAsSuggested(List<String> ids) async {
    if (ids.isEmpty) return;
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final batch = db.batch();
    for (var start = 0; start < ids.length; start += 400) {
      final chunk = ids.skip(start).take(400).toList();
      final placeholders = List.filled(chunk.length, '?').join(',');
      batch.update(tableCachedMedia, {'last_suggested_at': now},
          where: 'id IN ($placeholders)', whereArgs: chunk);
    }
    await batch.commit(noResult: true);
  }

  static Future<Map<String, int>> getPlayedCountsByUser() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT LOWER(REPLACE(user_handle, '@', '')) AS normalized_handle,
             SUM(played_count) AS total_played
      FROM $tableCachedMedia
      GROUP BY normalized_handle
    ''');

    final out = <String, int>{};
    for (final row in rows) {
      final handle = row['normalized_handle'] as String?;
      if (handle == null || handle.isEmpty) continue;
      out[handle] = (row['total_played'] as int?) ?? 0;
    }
    return out;
  }

  static Future<List<Tweet>> getUserCachedMedia(String userHandle, int limit,
      {Set<MediaFilter>? filters}) async {
    final db = await database;
    final rawHandle =
        userHandle.startsWith('@') ? userHandle.substring(1) : userHandle;
    final normalizedHandle = rawHandle.toLowerCase();

    String whereClause = "LOWER(REPLACE(user_handle, '@', '')) = ?";
    List<dynamic> whereArgs = [normalizedHandle];

    if (filters != null && filters.isNotEmpty) {
      final conditions = <String>[];
      for (final filter in filters) {
        switch (filter) {
          case MediaFilter.video:
            conditions.add('is_video = 1');
            break;
          case MediaFilter.image:
            conditions.add('(media_urls != "[]" AND is_video = 0)');
            break;
          case MediaFilter.text:
            conditions.add('media_urls = "[]"');
            break;
        }
      }
      if (conditions.isNotEmpty) {
        whereClause += ' AND (${conditions.join(' OR ')})';
      }
    }

    final List<Map<String, dynamic>> maps = await db.query(
      tableCachedMedia,
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'created_at DESC',
      limit: limit,
    );

    return List.generate(maps.length, (i) {
      return Tweet(
        id: maps[i]['id'] as String,
        text: maps[i]['text'] as String,
        userHandle: maps[i]['user_handle'] as String,
        userAvatarUrl: maps[i]['user_avatar_url'] as String?,
        mediaKey: maps[i]['media_key'] as String?,
        mediaUrls:
            List<String>.from(jsonDecode(maps[i]['media_urls'] as String)),
        thumbnailUrl: maps[i]['thumbnail_url'] as String?,
        retrievedVia: maps[i]['retrieved_via'] as String?,
        durationMs: maps[i]['duration_ms'] as int?,
        isVideo: (maps[i]['is_video'] as int) == 1,
        favoriteCount: (maps[i]['favorite_count'] as int?) ?? 0,
        replyCount: (maps[i]['reply_count'] as int?) ?? 0,
        isLiked: maps[i]['is_liked'] == 1,
        favoriteCountKnown: maps[i]['favorite_count'] != null,
        replyCountKnown: maps[i]['reply_count'] != null,
        isLikedKnown: maps[i]['is_liked'] != null,
        createdAt: maps[i]['created_at'] != null
            ? DateTime.fromMillisecondsSinceEpoch(maps[i]['created_at'] as int)
            : null,
      );
    });
  }

  static Future<List<Tweet>> getHashtagCachedMedia(String hashtag, int limit,
      {Set<MediaFilter>? filters}) async {
    final db = await database;

    String whereClause = 'text LIKE ?';
    List<dynamic> whereArgs = ['%$hashtag%'];

    if (filters != null && filters.isNotEmpty) {
      final conditions = <String>[];
      for (final filter in filters) {
        switch (filter) {
          case MediaFilter.video:
            conditions.add('is_video = 1');
            break;
          case MediaFilter.image:
            conditions.add('(media_urls != "[]" AND is_video = 0)');
            break;
          case MediaFilter.text:
            conditions.add('media_urls = "[]"');
            break;
        }
      }
      if (conditions.isNotEmpty) {
        whereClause += ' AND (${conditions.join(' OR ')})';
      }
    }

    final List<Map<String, dynamic>> maps = await db.query(
      tableCachedMedia,
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'created_at DESC',
      limit: limit,
    );

    return List.generate(maps.length, (i) {
      return Tweet(
        id: maps[i]['id'] as String,
        text: maps[i]['text'] as String,
        userHandle: maps[i]['user_handle'] as String,
        userAvatarUrl: maps[i]['user_avatar_url'] as String?,
        mediaKey: maps[i]['media_key'] as String?,
        mediaUrls:
            List<String>.from(jsonDecode(maps[i]['media_urls'] as String)),
        thumbnailUrl: maps[i]['thumbnail_url'] as String?,
        retrievedVia: maps[i]['retrieved_via'] as String?,
        durationMs: maps[i]['duration_ms'] as int?,
        isVideo: (maps[i]['is_video'] as int) == 1,
        favoriteCount: (maps[i]['favorite_count'] as int?) ?? 0,
        replyCount: (maps[i]['reply_count'] as int?) ?? 0,
        isLiked: maps[i]['is_liked'] == 1,
        favoriteCountKnown: maps[i]['favorite_count'] != null,
        replyCountKnown: maps[i]['reply_count'] != null,
        isLikedKnown: maps[i]['is_liked'] != null,
        createdAt: maps[i]['created_at'] != null
            ? DateTime.fromMillisecondsSinceEpoch(maps[i]['created_at'] as int)
            : null,
      );
    });
  }

  /// Videos already opened by the user must not be served as discoveries
  /// again on restart. This is a local-only playback index.
  static Future<Set<String>> getViewedVideoIds({int? limit, bool includeMediaKeys = false}) async {
    final db = await database;
    final rows = await db.query(tableViewHistory, columns: ['id', 'media_key'],
        orderBy: 'last_viewed DESC', limit: limit);
    return {
      for (final row in rows) row['id'] as String,
      if (includeMediaKeys)
        for (final row in rows)
          if (row['media_key'] != null) 'media:${row["media_key"]}',
    };
  }

  /// Record meaningful playback rather than counting a quick scroll past.
  /// Watch time is local, never sent to X or a recommendation service.
  static Future<void> recordMeaningfulVideoWatch(
      Tweet video, {int watchedSeconds = 7}) async {
    if (!video.isVideo || watchedSeconds < 7) return;
    await insertCachedMedia([video]);
    final db = await database;
    await db.rawUpdate('''
      UPDATE $tableCachedMedia
      SET duration_watched = COALESCE(duration_watched, 0) + ?,
          last_played_at = ?
      WHERE id = ?
    ''', [watchedSeconds, DateTime.now().millisecondsSinceEpoch, video.id]);
  }

  /// Recent meaningful watch history is used as a private topic signal.
  static Future<List<Tweet>> getMeaningfullyWatchedVideos(
      {int limit = 40}) async {
    final db = await database;
    final rows = await db.query(
      tableCachedMedia,
      columns: ['id', 'text', 'user_handle', 'media_urls', 'duration_ms', 'duration_watched'],
      where: 'is_video = 1 AND duration_watched >= 7 '
          'AND (duration_ms IS NULL OR duration_ms > 15000)',
      orderBy: 'last_played_at DESC, created_at DESC',
      limit: limit,
    );
    return [
      for (final row in rows)
        Tweet(
          id: row['id'] as String,
          text: (row['text'] as String?) ?? '',
          userHandle: (row['user_handle'] as String?) ?? '',
          mediaUrls: List<String>.from(
              jsonDecode((row['media_urls'] as String?) ?? '[]')),
          durationMs: row['duration_ms'] as int?,
          watchedSeconds: row['duration_watched'] as int?,
          isVideo: true,
        ),
    ];
  }

  /// Persist a duration resolved by media_kit for old cached/public videos.
  static Future<void> saveResolvedVideoDuration(
      String id, int durationMs) async {
    if (durationMs <= 0) return;
    final db = await database;
    await db.update(tableCachedMedia, {'duration_ms': durationMs},
        where: 'id = ?', whereArgs: [id]);
  }

  static Future<void> markMediaAsPlayed(String id, {Tweet? video}) async {
    // Even recommendations that were not in the cache must persist their
    // first view; otherwise the app rediscovers them on next launch.
    if (video != null) await insertCachedMedia([video]);
    final db = await database;
    await db.rawUpdate('''
      UPDATE $tableCachedMedia 
      SET played_count = played_count + 1, last_played_at = ? 
      WHERE id = ?
    ''', [DateTime.now().millisecondsSinceEpoch, id]);
  }

  static Future<int> getMediaPlayedCount(String id) async {
    final db = await database;
    final maps = await db.query(
      tableCachedMedia,
      columns: ['played_count'],
      where: 'id = ?',
      whereArgs: [id],
    );
    if (maps.isNotEmpty) {
      return (maps.first['played_count'] as int?) ?? 0;
    }
    return 0;
  }

  static Future<int> getUserPlayedCount(String userHandle) async {
    final db = await database;
    final normalized = userHandle.replaceAll('@', '').toLowerCase();
    final rows = await db.rawQuery('''
      SELECT SUM(played_count) AS total_played
      FROM $tableCachedMedia
      WHERE LOWER(REPLACE(user_handle, '@', '')) = ?
    ''', [normalized]);

    if (rows.isNotEmpty) {
      return (rows.first['total_played'] as int?) ?? 0;
    }
    return 0;
  }

  static Future<int> getCachedMediaCount() async {
    final db = await database;
    final countSq =
        await db.rawQuery('SELECT COUNT(*) as count FROM $tableCachedMedia');
    return countSq.first['count'] as int;
  }

  static Future<void> pruneCachedMedia({int threshold = 5000}) async {
    final db = await database;

    // A view today must not expire because the post itself is old.
    final sevenDaysAgo =
        DateTime.now().subtract(const Duration(days: 7)).millisecondsSinceEpoch;
    await db.delete(
      tableCachedMedia,
      where: 'created_at < ? AND COALESCE(last_played_at, 0) < ? AND id NOT IN (SELECT video_id FROM $tableLocalReactions WHERE reaction = 1)',
      whereArgs: [sevenDaysAgo, sevenDaysAgo],
    );

    // 2. Delete by count: If still over threshold, delete oldest watched items
    final countSq =
        await db.rawQuery('SELECT COUNT(*) as count FROM $tableCachedMedia');
    final count = countSq.first['count'] as int;

    if (count > threshold) {
      final deleteCount = count - threshold;
      await db.execute('''
        DELETE FROM $tableCachedMedia 
        WHERE id IN (
          SELECT id FROM $tableCachedMedia 
          WHERE id NOT IN (SELECT video_id FROM $tableLocalReactions WHERE reaction = 1)
          ORDER BY COALESCE(last_played_at, created_at) ASC 
          LIMIT ?
        )
      ''', [deleteCount]);
    }
  }

  static Future<void> purgeSeenMetadata() async {
    final db = await database;
    await db.transaction((tx) async {
      const keep = 'id NOT IN (SELECT video_id FROM $tableLocalReactions WHERE reaction = 1)';
      await tx.delete(tableCachedMedia,
          where: '(played_count > 0 OR duration_watched >= 7) AND $keep');
      await tx.delete(tableViewHistory, where: keep);
    });
  }

  static Future<void> close() async {
    if (_database != null) {
      await _database!.close();
      _database = null;
    }
  }
}
