import 'dart:async';

import 'package:sqflite/sqflite.dart';

import '../../domain/location_record.dart';
import 'location_store.dart';

/// SQLite-backed [LocationStore].
///
/// SQLite gives us transactional, crash-safe writes and indexed queries for
/// "what is due for upload", which a key-value store would not.
class SqliteLocationStore implements LocationStore {
  SqliteLocationStore._(this._db);

  static const _table = 'locations';
  static const _pending = 'pending';

  final Database _db;
  final _changes = StreamController<void>.broadcast();

  /// Opens (or creates) the database at [path]. Tests pass an FFI [factory].
  static Future<SqliteLocationStore> open(
    String path, {
    DatabaseFactory? factory,
  }) async {
    final db = await (factory ?? databaseFactory).openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE $_table (
              id TEXT PRIMARY KEY,
              latitude REAL NOT NULL,
              longitude REAL NOT NULL,
              accuracy REAL,
              recorded_at INTEGER NOT NULL,
              status TEXT NOT NULL,
              attempts INTEGER NOT NULL DEFAULT 0,
              next_attempt_at INTEGER,
              last_error TEXT,
              synced_at INTEGER
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_${_table}_pending '
            'ON $_table (status, next_attempt_at, recorded_at)',
          );
        },
      ),
    );
    return SqliteLocationStore._(db);
  }

  @override
  Stream<void> get changes => _changes.stream;

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  @override
  Future<void> insert(LocationRecord record) async {
    await _db.insert(
      _table,
      record.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    _notify();
  }

  @override
  Future<List<LocationRecord>> pending() async {
    final rows = await _db.query(
      _table,
      where: 'status = ?',
      whereArgs: [_pending],
      orderBy: 'recorded_at ASC',
    );
    return rows.map(LocationRecord.fromDbMap).toList();
  }

  @override
  Future<List<LocationRecord>> pendingDue(DateTime now, {int limit = 50}) async {
    final rows = await _db.query(
      _table,
      where: 'status = ? AND (next_attempt_at IS NULL OR next_attempt_at <= ?)',
      whereArgs: [_pending, now.toUtc().millisecondsSinceEpoch],
      orderBy: 'recorded_at ASC',
      limit: limit,
    );
    return rows.map(LocationRecord.fromDbMap).toList();
  }

  @override
  Future<DateTime?> nextPendingAttemptAt() async {
    final rows = await _db.rawQuery(
      'SELECT MIN(COALESCE(next_attempt_at, 0)) AS next '
      'FROM $_table WHERE status = ?',
      [_pending],
    );
    final ms = rows.first['next'] as int?;
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }

  @override
  Future<int> pendingCount() async {
    final rows = await _db.rawQuery(
      'SELECT COUNT(*) AS c FROM $_table WHERE status = ?',
      [_pending],
    );
    return rows.first['c']! as int;
  }

  @override
  Future<List<LocationRecord>> recent({int limit = 100}) async {
    final rows = await _db.query(
      _table,
      orderBy: 'recorded_at DESC',
      limit: limit,
    );
    return rows.map(LocationRecord.fromDbMap).toList();
  }

  @override
  Future<void> markSynced(List<String> ids, DateTime syncedAt) async {
    if (ids.isEmpty) return;
    final placeholders = List.filled(ids.length, '?').join(', ');
    await _db.rawUpdate(
      'UPDATE $_table SET status = ?, synced_at = ?, last_error = NULL, '
      'next_attempt_at = NULL WHERE id IN ($placeholders)',
      [SyncStatus.synced.name, syncedAt.toUtc().millisecondsSinceEpoch, ...ids],
    );
    _notify();
  }

  @override
  Future<void> markFailed(
    Map<String, DateTime> nextAttemptById,
    String error,
  ) async {
    if (nextAttemptById.isEmpty) return;
    final batch = _db.batch();
    nextAttemptById.forEach((id, nextAttempt) {
      batch.rawUpdate(
        'UPDATE $_table SET attempts = attempts + 1, last_error = ?, '
        'next_attempt_at = ? WHERE id = ? AND status = ?',
        [error, nextAttempt.toUtc().millisecondsSinceEpoch, id, _pending],
      );
    });
    await batch.commit(noResult: true);
    _notify();
  }

  @override
  Future<void> close() async {
    await _changes.close();
    await _db.close();
  }
}
