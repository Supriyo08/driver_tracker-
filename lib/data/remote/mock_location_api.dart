import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../domain/location_record.dart';
import 'location_api.dart';

class MockServerStats {
  const MockServerStats({
    this.requests = 0,
    this.stored = 0,
    this.duplicatesIgnored = 0,
    this.failuresInjected = 0,
  });

  final int requests;
  final int stored;
  final int duplicatesIgnored;
  final int failuresInjected;
}

/// In-process mock backend that behaves like a real idempotent REST endpoint.
///
/// It stores records by id (so re-sent records are counted as duplicates and
/// not stored again) and can inject failures for demos and tests:
/// - [failNextRequests]: the next N requests fail before anything is stored.
/// - [failureRate]: random share of requests that fail.
/// - [dropNextResponse]: the next batch is stored, but the response is
///   "lost", so the client has to retry a request that actually succeeded.
class MockLocationApi implements LocationApi {
  MockLocationApi({
    this.latency = const Duration(milliseconds: 300),
    this.failureRate = 0,
    bool Function()? isReachable,
    Random? random,
  })  : _isReachable = isReachable ?? (() => true),
        _random = random ?? Random();

  Duration latency;
  double failureRate;
  int failNextRequests = 0;
  bool dropNextResponse = false;

  final bool Function() _isReachable;
  final Random _random;
  final Map<String, Map<String, Object?>> _records = {};

  final ValueNotifier<MockServerStats> stats =
      ValueNotifier(const MockServerStats());

  Set<String> get storedIds => Set.unmodifiable(_records.keys);

  @override
  Future<UploadResult> upload(List<LocationRecord> records) async {
    _bump(requests: 1);
    if (latency > Duration.zero) await Future<void>.delayed(latency);

    if (!_isReachable()) {
      throw const SyncApiException('Network unreachable');
    }
    if (failNextRequests > 0) {
      failNextRequests--;
      _bump(failures: 1);
      throw const SyncApiException('HTTP 503 Service Unavailable (injected)');
    }
    if (failureRate > 0 && _random.nextDouble() < failureRate) {
      _bump(failures: 1);
      throw const SyncApiException('HTTP 500 Internal Server Error (injected)');
    }

    var duplicates = 0;
    for (final record in records) {
      if (_records.containsKey(record.id)) {
        duplicates++;
      } else {
        _records[record.id] = record.toApiJson();
      }
    }
    _bump(duplicates: duplicates);

    if (dropNextResponse) {
      dropNextResponse = false;
      _bump(failures: 1);
      throw const SyncApiException(
        'Response lost after the server stored the batch (injected)',
      );
    }
    return UploadResult(records.map((r) => r.id).toSet());
  }

  void _bump({int requests = 0, int duplicates = 0, int failures = 0}) {
    final s = stats.value;
    stats.value = MockServerStats(
      requests: s.requests + requests,
      stored: _records.length,
      duplicatesIgnored: s.duplicatesIgnored + duplicates,
      failuresInjected: s.failuresInjected + failures,
    );
  }
}
