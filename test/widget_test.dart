import 'dart:async';

import 'package:driver_tracker/app.dart';
import 'package:driver_tracker/data/local/in_memory_location_store.dart';
import 'package:driver_tracker/data/location/location_source.dart';
import 'package:driver_tracker/data/location_repository.dart';
import 'package:driver_tracker/data/remote/mock_location_api.dart';
import 'package:driver_tracker/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_helpers.dart';

/// GPS that only produces a fix when the test calls [emit].
class FakeLocationSource implements LocationSource {
  StreamController<LocationFix>? _fixes;

  @override
  Future<void> ensureReady() async {}

  @override
  Stream<LocationFix> watch() {
    // A Future-returning onCancel makes subscription.cancel() complete inside
    // the test's fake-async zone. Without it, cancel() returns a root-zone
    // future that only completes after the test body, so
    // TrackingCubit.stop() would never get past its `await cancel()`.
    final fixes = StreamController<LocationFix>(onCancel: () async {});
    _fixes = fixes;
    return fixes.stream;
  }

  void emit(double latitude, double longitude) => _fixes!.add(
        LocationFix(
          latitude: latitude,
          longitude: longitude,
          accuracy: 8,
          timestamp: DateTime.utc(2026, 1, 1, 12),
        ),
      );
}

typedef TestApp = ({
  MockLocationApi api,
  FakeConnectivity connectivity,
  FakeLocationSource gps,
});

/// Pumps the real app, wired as in `main.dart` but with the in-memory store,
/// the mock backend and controllable connectivity and GPS.
Future<TestApp> pumpApp(WidgetTester tester, {required bool online}) async {
  final store = InMemoryLocationStore();
  final api = MockLocationApi(latency: Duration.zero);
  final connectivity = FakeConnectivity(online: online);
  final sync = SyncService(store: store, api: api, connectivity: connectivity);
  final repository = LocationRepository(
    store: store,
    onRecordSaved: sync.requestSync,
  );
  final gps = FakeLocationSource();

  // Runs after the test framework has unmounted the app.
  addTearDown(() async {
    await sync.dispose();
    await store.close();
  });

  await sync.start();
  await tester.pumpWidget(
    DriverTrackerApp(
      dependencies: AppDependencies(
        repository: repository,
        syncService: sync,
        deviceSource: gps,
        simulatedSource: gps,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (api: api, connectivity: connectivity, gps: gps);
}

void main() {
  testWidgets('launches to an empty tracking screen', (tester) async {
    await pumpApp(tester, online: true);

    expect(find.text('Driver Tracker'), findsOneWidget);
    expect(find.text('Not tracking'), findsOneWidget);
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Recorded locations (0)'), findsOneWidget);
    expect(find.text('No locations recorded yet.'), findsOneWidget);
    expect(find.text('Start tracking'), findsOneWidget);
  });

  testWidgets(
      'a location captured offline shows as pending, then synced when back '
      'online', (tester) async {
    final app = await pumpApp(tester, online: false);
    expect(find.text('Offline'), findsOneWidget);

    await tester.tap(find.text('Start tracking'));
    await tester.pumpAndSettle();
    expect(find.text('Tracking'), findsOneWidget);
    expect(find.text('Stop tracking'), findsOneWidget);

    app.gps.emit(22.5726, 88.3639);
    await tester.pumpAndSettle();

    expect(find.text('Recorded locations (1)'), findsOneWidget);
    expect(find.text('22.57260, 88.36390'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(app.api.storedIds, isEmpty);

    app.connectivity.set(true);
    await tester.pumpAndSettle();

    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Synced'), findsOneWidget);
    expect(find.text('Pending'), findsNothing);
    expect(app.api.storedIds, hasLength(1));

    await tester.tap(find.text('Stop tracking'));
    await tester.pumpAndSettle();
    expect(find.text('Not tracking'), findsOneWidget);
  });
}
