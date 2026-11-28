import '../../domain/location_record.dart';

/// Local, durable persistence for captured locations.
///
/// Every fix is written here first, whether or not the device is online.
/// The sync layer only ever reads from and updates this store, so nothing is
/// lost if the app is killed between capture and upload.
abstract interface class LocationStore {
  /// Inserts a record. Inserting an id that already exists is a no-op.
  Future<void> insert(LocationRecord record);

  /// All records not yet acknowledged by the server, oldest first.
  Future<List<LocationRecord>> pending();

  /// Pending records whose backoff has expired at [now], oldest first.
  Future<List<LocationRecord>> pendingDue(DateTime now, {int limit = 50});

  /// Earliest time any pending record may be retried, or null if none pending.
  Future<DateTime?> nextPendingAttemptAt();

  Future<int> pendingCount();

  /// Most recent records (any status), newest first.
  Future<List<LocationRecord>> recent({int limit = 100});

  Future<void> markSynced(List<String> ids, DateTime syncedAt);

  /// Increments the attempt counter for each id and stores its next allowed
  /// attempt time.
  Future<void> markFailed(Map<String, DateTime> nextAttemptById, String error);

  /// Emits after every write, so readers can refresh.
  Stream<void> get changes;

  Future<void> close();
}
