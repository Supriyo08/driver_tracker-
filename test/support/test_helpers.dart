import 'dart:async';

import 'package:driver_tracker/data/connectivity/connectivity_monitor.dart';
import 'package:driver_tracker/data/local/sqlite_location_store.dart';
import 'package:driver_tracker/domain/location_record.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Real SQLite on the host machine (no device needed), file-backed so tests
/// can close and reopen the database to simulate an app restart.
Future<SqliteLocationStore> openTestStore(String path) =>
    SqliteLocationStore.open(path, factory: databaseFactoryFfiNoIsolate);

class FakeConnectivity implements ConnectivityMonitor {
  FakeConnectivity({bool online = false}) : _online = online;

  bool _online;
  final _controller = StreamController<bool>.broadcast();

  @override
  Future<bool> get isOnline async => _online;

  @override
  Stream<bool> get onStatusChange => _controller.stream;

  void set(bool online) {
    _online = online;
    _controller.add(online);
  }
}

LocationRecord testRecord(String id, {required DateTime recordedAt}) =>
    LocationRecord(
      id: id,
      latitude: 22.5726,
      longitude: 88.3639,
      accuracy: 8,
      recordedAt: recordedAt,
    );

/// Lets queued stream events (e.g. a connectivity change) be delivered.
Future<void> flushEvents() => Future<void>.delayed(Duration.zero);
