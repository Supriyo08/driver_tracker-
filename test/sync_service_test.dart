import 'dart:io';

import 'package:driver_tracker/data/local/sqlite_location_store.dart';
import 'package:driver_tracker/data/remote/mock_location_api.dart';
import 'package:driver_tracker/sync/retry_policy.dart';
import 'package:driver_tracker/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_helpers.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory tempDir;
  late String dbPath;
  late SqliteLocationStore store;
  late MockLocationApi api;
  late FakeConnectivity connectivity;
  late DateTime now;
  SyncService? sync;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('sync_test');
    dbPath = p.join(tempDir.path, 'locations.db');
    store = await openTestStore(dbPath);
    api = MockLocationApi(latency: Duration.zero);
    now = DateTime.utc(2026, 1, 1, 12);
  });

  tearDown(() async {
    await sync?.dispose();
    sync = null;
    await store.close();
    await tempDir.delete(recursive: true);
  });

  /// The clock is controlled by the test; backoff is long and jitter-free so
  /// the real retry timer never fires during a test.
  Future<SyncService> startSync({required bool online}) async {
    connectivity = FakeConnectivity(online: online);
    final service = SyncService(
      store: store,
      api: api,
      connectivity: connectivity,
      clock: () => now,
      retryPolicy: RetryPolicy(
        baseDelay: const Duration(minutes: 1),
        maxDelay: const Duration(hours: 1),
        jitterFraction: 0,
      ),
    );
    await service.start();
    return sync = service;
  }

  test('records stay pending offline and upload when connectivity returns',
      () async {
    final service = await startSync(online: false);
    await store.insert(testRecord('a', recordedAt: now));
    await store.insert(testRecord('b', recordedAt: now));

    await service.syncNow();
    expect(api.stats.value.requests, 0, reason: 'no requests while offline');
    expect(await store.pendingCount(), 2);

    connectivity.set(true);
    await flushEvents(); // reconnect triggers a sync run
    await service.syncNow(); // waits for that run to finish

    expect(await store.pendingCount(), 0);
    expect(api.storedIds, {'a', 'b'});
    expect(api.stats.value.requests, 1);
  });

  test('a failed upload is retried after backoff and then succeeds', () async {
    final service = await startSync(online: true);
    await store.insert(testRecord('a', recordedAt: now));
    api.failNextRequests = 1;

    await service.syncNow();
    final failed = (await store.pending()).single;
    expect(failed.attempts, 1);
    expect(failed.lastError, contains('503'));
    expect(failed.nextAttemptAt, now.add(const Duration(minutes: 1)));
    expect(service.snapshot.nextRetryAt, isNotNull);

    // Still inside the backoff window: no new request.
    await service.syncNow();
    expect(api.stats.value.requests, 1);

    now = now.add(const Duration(minutes: 1));
    await service.syncNow();
    expect(api.stats.value.requests, 2);
    expect(await store.pendingCount(), 0);
    expect(api.storedIds, {'a'});
  });

  test('a retry after a lost response does not create a duplicate', () async {
    final service = await startSync(online: true);
    await store.insert(testRecord('a', recordedAt: now));

    // Server stores the record, but the client never sees the response.
    api.dropNextResponse = true;
    await service.syncNow();
    expect(api.storedIds, {'a'});
    expect(await store.pendingCount(), 1, reason: 'client must retry');

    now = now.add(const Duration(minutes: 1));
    await service.syncNow();

    expect(await store.pendingCount(), 0);
    expect(api.stats.value.stored, 1, reason: 'stored exactly once');
    expect(api.stats.value.duplicatesIgnored, 1,
        reason: 'same stable id was re-sent and recognised');
  });

  test('concurrent sync triggers never upload the same record twice',
      () async {
    api.latency = const Duration(milliseconds: 50);
    final service = await startSync(online: true);
    await store.insert(testRecord('a', recordedAt: now));
    await store.insert(testRecord('b', recordedAt: now));

    // New fix, reconnect and a button tap all firing at once.
    await Future.wait([
      service.syncNow(),
      service.syncNow(),
      service.syncNow(ignoreBackoff: true),
    ]);

    expect(api.stats.value.requests, 1);
    expect(api.stats.value.duplicatesIgnored, 0);
    expect(await store.pendingCount(), 0);
  });

  test('records captured offline are uploaded after an app restart', () async {
    final first = await startSync(online: false);
    await store.insert(testRecord('a', recordedAt: now));
    await first.dispose();
    sync = null;
    await store.close(); // app killed while offline

    store = await openTestStore(dbPath); // relaunched with network
    await startSync(online: true); // start() syncs immediately

    expect(await store.pendingCount(), 0);
    expect(api.storedIds, {'a'});
  });
}
