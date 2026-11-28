import 'dart:async';

import 'package:equatable/equatable.dart';

import '../data/connectivity/connectivity_monitor.dart';
import '../data/local/location_store.dart';
import '../data/remote/location_api.dart';
import '../domain/location_record.dart';
import 'retry_policy.dart';

class SyncSnapshot extends Equatable {
  const SyncSnapshot({
    this.isOnline = false,
    this.isSyncing = false,
    this.lastSyncAt,
    this.lastError,
    this.nextRetryAt,
  });

  final bool isOnline;
  final bool isSyncing;
  final DateTime? lastSyncAt;
  final String? lastError;
  final DateTime? nextRetryAt;

  @override
  List<Object?> get props =>
      [isOnline, isSyncing, lastSyncAt, lastError, nextRetryAt];
}

/// Uploads pending records from the [LocationStore] to the [LocationApi].
///
/// Guarantees:
/// * **Single flight**: only one upload run at a time. Concurrent triggers
///   (new fix, reconnect, retry timer, manual button) queue behind it, so the
///   same pending rows are never sent by two runs at once.
/// * **At-least-once delivery, no duplicates**: a record stays pending until
///   the server acknowledges its id. If a response is lost, the same id is
///   re-sent and the idempotent server acknowledges it without storing it again.
/// * **Backoff**: failed records are given a per-record `nextAttemptAt` using
///   [RetryPolicy], and a timer wakes the service when the earliest one is due.
/// * **Reconnect**: when connectivity returns, backoff is skipped and
///   everything pending is attempted immediately.
class SyncService {
  SyncService({
    required LocationStore store,
    required LocationApi api,
    required ConnectivityMonitor connectivity,
    RetryPolicy? retryPolicy,
    DateTime Function()? clock,
    this.batchSize = 50,
  })  : _store = store,
        _api = api,
        _connectivity = connectivity,
        _retryPolicy = retryPolicy ?? RetryPolicy(),
        _clock = clock ?? (() => DateTime.now().toUtc());

  final LocationStore _store;
  final LocationApi _api;
  final ConnectivityMonitor _connectivity;
  final RetryPolicy _retryPolicy;
  final DateTime Function() _clock;
  final int batchSize;

  static final _farFuture = DateTime.utc(9999);

  final _snapshots = StreamController<SyncSnapshot>.broadcast();
  StreamSubscription<bool>? _connectivitySub;
  Timer? _retryTimer;
  Future<void>? _inFlight;
  bool _disposed = false;

  bool _online = false;
  bool _syncing = false;
  DateTime? _lastSyncAt;
  String? _lastError;
  DateTime? _nextRetryAt;

  SyncSnapshot get snapshot => SyncSnapshot(
        isOnline: _online,
        isSyncing: _syncing,
        lastSyncAt: _lastSyncAt,
        lastError: _lastError,
        nextRetryAt: _nextRetryAt,
      );

  Stream<SyncSnapshot> get snapshots => _snapshots.stream;

  Future<void> start() async {
    _connectivitySub = _connectivity.onStatusChange.listen(_onConnectivity);
    _online = await _connectivity.isOnline;
    _emit();
    if (_online) await syncNow(ignoreBackoff: true);
  }

  /// Fire-and-forget trigger, e.g. after a new fix is stored.
  void requestSync() => unawaited(syncNow());

  /// Runs one sync pass. If a pass is already running, waits for it and then
  /// runs another, so records written in the meantime are included.
  Future<void> syncNow({bool ignoreBackoff = false}) async {
    while (true) {
      if (_disposed) return;
      final current = _inFlight;
      if (current == null) break;
      await current;
    }
    // No await between the check above and this assignment: start is atomic.
    final run = _run(ignoreBackoff: ignoreBackoff);
    _inFlight = run;
    try {
      await run;
    } finally {
      if (identical(_inFlight, run)) _inFlight = null;
    }
  }

  void _onConnectivity(bool online) {
    if (_disposed || online == _online) return;
    _online = online;
    if (online) {
      unawaited(syncNow(ignoreBackoff: true));
    } else {
      _cancelRetry();
    }
    _emit();
  }

  Future<void> _run({required bool ignoreBackoff}) async {
    _cancelRetry();
    if (!_online) {
      _emit();
      return;
    }
    _syncing = true;
    _emit();
    try {
      while (!_disposed && _online) {
        final dueBefore = ignoreBackoff ? _farFuture : _clock();
        final batch = await _store.pendingDue(dueBefore, limit: batchSize);
        if (batch.isEmpty) break;
        final allAccepted = await _uploadBatch(batch);
        // Stop on any failure: the rest waits for the backoff timer instead of
        // hammering a backend that is struggling.
        if (!allAccepted) break;
      }
    } on Object catch (e) {
      _lastError = 'Sync failed: $e';
    } finally {
      _syncing = false;
      if (!_disposed) {
        try {
          await _scheduleRetry();
        } on Object catch (e) {
          _lastError = 'Could not schedule retry: $e';
        }
        _emit();
      }
    }
  }

  /// Returns true if every record in [batch] was acknowledged.
  Future<bool> _uploadBatch(List<LocationRecord> batch) async {
    try {
      final result = await _api.upload(batch);
      final accepted = <String>[];
      final rejected = <LocationRecord>[];
      for (final record in batch) {
        if (result.acceptedIds.contains(record.id)) {
          accepted.add(record.id);
        } else {
          rejected.add(record);
        }
      }
      await _store.markSynced(accepted, _clock());
      _lastSyncAt = _clock();
      if (rejected.isEmpty) {
        _lastError = null;
        return true;
      }
      await _markFailed(rejected, 'Server did not acknowledge record');
      return false;
    } on SyncApiException catch (e) {
      await _markFailed(batch, e.message);
      return false;
    }
  }

  Future<void> _markFailed(List<LocationRecord> records, String error) async {
    final now = _clock();
    await _store.markFailed(
      {
        for (final r in records)
          r.id: now.add(_retryPolicy.delayFor(r.attempts + 1)),
      },
      error,
    );
    _lastError = error;
  }

  Future<void> _scheduleRetry() async {
    _cancelRetry();
    if (_disposed || !_online) return;
    final next = await _store.nextPendingAttemptAt();
    if (next == null || _disposed) return;
    var delay = next.difference(_clock());
    if (delay.isNegative) delay = Duration.zero;
    _nextRetryAt = _clock().add(delay);
    _retryTimer = Timer(delay, () {
      _nextRetryAt = null;
      requestSync();
    });
  }

  void _cancelRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _nextRetryAt = null;
  }

  void _emit() {
    if (!_snapshots.isClosed) _snapshots.add(snapshot);
  }

  /// Stops triggers and waits for an in-progress run to finish.
  Future<void> dispose() async {
    _disposed = true;
    _cancelRetry();
    await _connectivitySub?.cancel();
    final inFlight = _inFlight;
    if (inFlight != null) await inFlight;
    await _snapshots.close();
  }
}
