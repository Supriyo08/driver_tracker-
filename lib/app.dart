import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'data/connectivity/connectivity_monitor.dart';
import 'data/location/location_source.dart';
import 'data/location_repository.dart';
import 'data/remote/mock_location_api.dart';
import 'features/sync/sync_cubit.dart';
import 'features/tracking/tracking_cubit.dart';
import 'sync/sync_service.dart';
import 'ui/home_page.dart';
import 'ui/theme.dart';

/// Everything the widget tree needs, wired once in `main.dart`.
class AppDependencies {
  const AppDependencies({
    required this.repository,
    required this.syncService,
    required this.deviceSource,
    required this.simulatedSource,
    this.connectivityOverride,
    this.mockApi,
  });

  final LocationRepository repository;
  final SyncService syncService;
  final LocationSource deviceSource;
  final LocationSource simulatedSource;

  /// Demo-only controls. Null when running against a real backend.
  final OverridableConnectivityMonitor? connectivityOverride;
  final MockLocationApi? mockApi;
}

class DriverTrackerApp extends StatelessWidget {
  const DriverTrackerApp({super.key, required this.dependencies});

  final AppDependencies dependencies;

  @override
  Widget build(BuildContext context) {
    final d = dependencies;
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (_) => TrackingCubit(
            repository: d.repository,
            deviceSource: d.deviceSource,
            simulatedSource: d.simulatedSource,
          ),
        ),
        BlocProvider(
          create: (_) => SyncCubit(
            service: d.syncService,
            repository: d.repository,
          ),
        ),
      ],
      child: MaterialApp(
        title: 'Driver Tracker',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(Brightness.light),
        darkTheme: buildAppTheme(Brightness.dark),
        themeMode: ThemeMode.system,
        home: HomePage(
          connectivityOverride: d.connectivityOverride,
          mockApi: d.mockApi,
        ),
      ),
    );
  }
}
