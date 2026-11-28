import 'dart:async';

import '../../domain/location_record.dart';
import 'location_store.dart';

/// [LocationStore] kept in memory. Used in widget tests, and on the web as a
/// fallback when SQLite (WebAssembly) cannot be loaded.
///
/// Mirrors `SqliteLocationStore` query for query, so the sync layer behaves
/// the same. Records survive going offline and coming back, but not an app
/// restart or page reload.
class InMemoryLocationStore implements LocationStore {
  // Rows in the same shape SQLite stores them, keyed by id. Insertion order
  // is kept, so ties on recorded_at sort stably.
  final _rows = <String, Map<String, Object?>>{};
  final _changes = StreamController<void>.broadcast();

  static final _pending = SyncStatus.pending.name;

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  Iterable<Map<String, Object?>> get _pendingRows =>
      _rows.values.where((r) => r['status'] == _pending);

  static int _recordedAt(Map<String, Object?> r) => r['recorded_at']! as int;

  static List<LocationRecord> _toRecords(
    Iterable<Map<String, Object?>> rows, {
    bool newestFirst = false,
    int? limit,
  }) {
    final sorted = rows.toList()
      ..sort((a, b) => newestFirst
          ? _recordedAt(b).compareTo(_recordedAt(a))
          : _recordedAt(a).compareTo(_recordedAt(b)));
    final limited = limit == null ? sorted : sorted.take(limit);
    return limited.map(LocationRecord.fromDbMap).toList();
  }

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<void> insert(LocationRecord record) async {
    _rows.putIfAbsent(record.id, record.toDbMap);
    _notify();
  }

  @override
  Future<List<LocationRecord>> pending() async => _toRecords(_pendingRows);

  @override
  Future<List<LocationRecord>> pendingDue(DateTime now, {int limit = 50}) async {
    final nowMs = now.toUtc().millisecondsSinceEpoch;
    return _toRecords(
      _pendingRows.where((r) {
        final next = r['next_attempt_at'] as int?;
        return next == null || next <= nowMs;
      }),
      limit: limit,
    );
  }

  @override
  Future<DateTime?> nextPendingAttemptAt() async {
    int? min;
    for (final r in _pendingRows) {
      final next = (r['next_attempt_at'] as int?) ?? 0;
      if (min == null || next < min) min = next;
    }
    return min == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(min, isUtc: true);
  }

  @override
  Future<int> pendingCount() async => _pendingRows.length;

  @override
  Future<List<LocationRecord>> recent({int limit = 100}) async =>
      _toRecords(_rows.values, newestFirst: true, limit: limit);

  @override
  Future<void> markSynced(List<String> ids, DateTime syncedAt) async {
    if (ids.isEmpty) return;
    final syncedMs = syncedAt.toUtc().millisecondsSinceEpoch;
    for (final id in ids) {
      final row = _rows[id];
      if (row == null) continue;
      row
        ..['status'] = SyncStatus.synced.name
        ..['synced_at'] = syncedMs
        ..['last_error'] = null
        ..['next_attempt_at'] = null;
    }
    _notify();
  }

  @override
  Future<void> markFailed(
    Map<String, DateTime> nextAttemptById,
    String error,
  ) async {
    if (nextAttemptById.isEmpty) return;
    nextAttemptById.forEach((id, nextAttempt) {
      final row = _rows[id];
      if (row == null || row['status'] != _pending) return;
      row
        ..['attempts'] = (row['attempts']! as int) + 1
        ..['last_error'] = error
        ..['next_attempt_at'] = nextAttempt.toUtc().millisecondsSinceEpoch;
    });
    _notify();
  }

  @override
  Future<void> close() async {
    await _changes.close();
  }
}
