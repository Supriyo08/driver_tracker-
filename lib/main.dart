import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import 'app.dart';
import 'data/connectivity/connectivity_monitor.dart';
import 'data/local/in_memory_location_store.dart';
import 'data/local/location_store.dart';
import 'data/local/sqlite_location_store.dart';
import 'data/location/geolocator_location_source.dart';
import 'data/location/simulated_location_source.dart';
import 'data/location_repository.dart';
import 'data/remote/http_location_api.dart';
import 'data/remote/location_api.dart';
import 'data/remote/mock_location_api.dart';
import 'sync/sync_service.dart';

/// Set with `--dart-define=API_BASE_URL=https://host/api/` to use a real
/// backend. Empty (default) uses the in-app mock server.
const _apiBaseUrl = String.fromEnvironment('API_BASE_URL');

/// The `sqflite` plugin has no web implementation, so the web build runs
/// SQLite compiled to WebAssembly, persisted in IndexedDB. That needs
/// `web/sqlite3.wasm` and `web/sqflite_sw.js`, created by
/// `dart run sqflite_common_ffi_web:setup`.
///
/// If they are missing or fail to load, records are kept in memory (lost on
/// reload) rather than letting the error stop the app from rendering.
Future<LocationStore> _openWebStore() async {
  try {
    return await SqliteLocationStore.open(
      'driver_tracker.db',
      factory: databaseFactoryFfiWeb,
    ).timeout(const Duration(seconds: 10));
  } on Object catch (e) {
    debugPrint('Web SQLite unavailable, keeping records in memory only: $e');
    return InMemoryLocationStore();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Composition root: the only place that knows concrete implementations.
  final LocationStore store = kIsWeb
      ? await _openWebStore()
      : await SqliteLocationStore.open(
          p.join(await getDatabasesPath(), 'driver_tracker.db'),
        );

  final connectivity = OverridableConnectivityMonitor(ConnectivityPlusMonitor());

  MockLocationApi? mockApi;
  final LocationApi api;
  if (_apiBaseUrl.isEmpty) {
    mockApi = MockLocationApi(isReachable: () => !connectivity.forcedOffline);
    api = mockApi;
  } else {
    api = HttpLocationApi(baseUri: Uri.parse(_apiBaseUrl));
  }

  final syncService = SyncService(
    store: store,
    api: api,
    connectivity: connectivity,
  );

  final repository = LocationRepository(
    store: store,
    onRecordSaved: syncService.requestSync,
  );

  // Uploads anything left pending from a previous session (crash, kill,
  // no network) as soon as we are online. Not awaited: the UI should not
  // wait for the network.
  unawaited(syncService.start());

  runApp(
    DriverTrackerApp(
      dependencies: AppDependencies(
        repository: repository,
        syncService: syncService,
        deviceSource: const GeolocatorLocationSource(),
        simulatedSource: SimulatedLocationSource(),
        connectivityOverride: connectivity,
        mockApi: mockApi,
      ),
    ),
  );
}
