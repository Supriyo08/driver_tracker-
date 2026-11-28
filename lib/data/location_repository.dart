import 'package:uuid/uuid.dart';

import '../domain/location_record.dart';
import 'local/location_store.dart';
import 'location/location_source.dart';

/// The one entry point the UI layer uses for location data.
///
/// Writes always go to the local store first (offline-first). Upload is a
/// separate concern: the repository only signals [onRecordSaved] so the sync
/// layer can pick the new record up.
class LocationRepository {
  LocationRepository({
    required LocationStore store,
    required void Function() onRecordSaved,
    Uuid? uuid,
  })  : _store = store,
        _onRecordSaved = onRecordSaved,
        _uuid = uuid ?? const Uuid();

  final LocationStore _store;
  final void Function() _onRecordSaved;
  final Uuid _uuid;

  Future<LocationRecord> saveFix(LocationFix fix) async {
    final record = LocationRecord(
      // Stable id assigned once, at capture time. Every retry reuses it.
      id: _uuid.v4(),
      latitude: fix.latitude,
      longitude: fix.longitude,
      accuracy: fix.accuracy,
      recordedAt: fix.timestamp.toUtc(),
    );
    await _store.insert(record);
    _onRecordSaved();
    return record;
  }

  Stream<List<LocationRecord>> watchRecent({int limit = 100}) =>
      _watch(() => _store.recent(limit: limit));

  Stream<int> watchPendingCount() => _watch(_store.pendingCount);

  Stream<T> _watch<T>(Future<T> Function() query) async* {
    yield await query();
    await for (final _ in _store.changes) {
      yield await query();
    }
  }
}
