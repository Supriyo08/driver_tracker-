import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/connectivity/connectivity_monitor.dart';
import '../data/remote/mock_location_api.dart';
import '../features/sync/sync_cubit.dart';
import '../features/tracking/tracking_cubit.dart';
import '../features/tracking/tracking_state.dart';
import 'theme.dart';
import 'widgets/demo_controls.dart';
import 'widgets/record_tile.dart';
import 'widgets/status_panel.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, this.connectivityOverride, this.mockApi});

  final OverridableConnectivityMonitor? connectivityOverride;
  final MockLocationApi? mockApi;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Coming back to the foreground is a good moment to flush the queue.
    _lifecycle = AppLifecycleListener(
      onResume: () => context.read<SyncCubit>().syncNow(),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Side margin that keeps the content column at most maxContentWidth wide
    // and centred on large screens; 16 px on phones.
    final side =
        max(16.0, (MediaQuery.sizeOf(context).width - maxContentWidth) / 2);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: side,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.local_shipping_outlined, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Text(
              'Driver Tracker',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
      body: BlocConsumer<TrackingCubit, TrackingState>(
        listenWhen: (a, b) =>
            b.errorMessage != null && a.errorMessage != b.errorMessage,
        listener: (context, state) => ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(state.errorMessage!))),
        builder: (context, tracking) {
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 8, side, 8),
                sliver: SliverList.list(
                  children: [
                    const StatusPanel(),
                    if (widget.connectivityOverride != null &&
                        widget.mockApi != null) ...[
                      const SizedBox(height: 12),
                      DemoControls(
                        connectivity: widget.connectivityOverride!,
                        mockApi: widget.mockApi!,
                      ),
                    ],
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Recorded locations (${tracking.records.length})',
                            style: theme.textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (tracking.records.isNotEmpty)
                          Text(
                            'Newest first',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (tracking.records.isEmpty)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, 40, side, 96),
                  sliver: const SliverToBoxAdapter(child: _EmptyState()),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, 0, side, 96),
                  sliver: SliverList.separated(
                    itemCount: tracking.records.length,
                    itemBuilder: (_, i) =>
                        RecordTile(record: tracking.records[i]),
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                  ),
                ),
            ],
          );
        },
      ),
      // Lines the button up with the right edge of the content column.
      floatingActionButton: Padding(
        padding: EdgeInsets.only(right: side - 16),
        child: BlocBuilder<TrackingCubit, TrackingState>(
          builder: (context, state) {
            final cubit = context.read<TrackingCubit>();
            final scheme = theme.colorScheme;
            return switch (state.status) {
              TrackingStatus.stopped => FloatingActionButton.extended(
                  onPressed: cubit.start,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Start tracking'),
                ),
              TrackingStatus.starting => const FloatingActionButton.extended(
                  onPressed: null,
                  icon: SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  label: Text('Starting…'),
                ),
              TrackingStatus.tracking => FloatingActionButton.extended(
                  onPressed: cubit.stop,
                  backgroundColor: scheme.errorContainer,
                  foregroundColor: scheme.onErrorContainer,
                  icon: const Icon(Icons.stop_rounded),
                  label: const Text('Stop tracking'),
                ),
            };
          },
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.route_outlined,
                size: 32,
                color: scheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'No locations recorded yet.',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              'Start tracking and each GPS fix will appear here. '
              'It is saved on the device first, so nothing is lost offline.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
