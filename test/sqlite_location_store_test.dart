import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_helpers.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory tempDir;
  late String dbPath;
  final t0 = DateTime.utc(2026, 1, 1, 12);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('store_test');
    dbPath = p.join(tempDir.path, 'locations.db');
  });

  tearDown(() => tempDir.delete(recursive: true));

  test('pending records survive an app restart', () async {
    var store = await openTestStore(dbPath);
    await store.insert(testRecord('a', recordedAt: t0));
    await store.insert(testRecord('b', recordedAt: t0.add(const Duration(seconds: 1))));
    await store.insert(testRecord('c', recordedAt: t0.add(const Duration(seconds: 2))));
    await store.markSynced(['a'], t0);
    await store.close(); // app killed

    store = await openTestStore(dbPath); // app relaunched
    final pending = await store.pending();
    expect(pending.map((r) => r.id), ['b', 'c']);
    expect(await store.pendingCount(), 2);
    await store.close();
  });

  test('inserting the same id twice keeps a single row', () async {
    final store = await openTestStore(dbPath);
    await store.insert(testRecord('a', recordedAt: t0));
    await store.insert(testRecord('a', recordedAt: t0));
    expect(await store.recent(), hasLength(1));
    await store.close();
  });

  test('a failed record is hidden until its backoff expires', () async {
    final store = await openTestStore(dbPath);
    await store.insert(testRecord('a', recordedAt: t0));

    final retryAt = t0.add(const Duration(minutes: 1));
    await store.markFailed({'a': retryAt}, 'HTTP 503');

    expect(await store.pendingDue(t0), isEmpty);
    final due = await store.pendingDue(retryAt);
    expect(due.single.attempts, 1);
    expect(due.single.lastError, 'HTTP 503');
    expect(await store.nextPendingAttemptAt(), retryAt);
    await store.close();
  });
}
