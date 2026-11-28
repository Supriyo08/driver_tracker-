import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../features/sync/sync_cubit.dart';
import '../../features/sync/sync_state.dart';
import '../../features/tracking/tracking_cubit.dart';
import '../../features/tracking/tracking_state.dart';
import '../theme.dart';
import 'format.dart';
import 'pill.dart';

/// Header card: tracking state, connectivity, sync figures and controls.
class StatusPanel extends StatelessWidget {
  const StatusPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final tracking = context.watch<TrackingCubit>().state;
    final sync = context.watch<SyncCubit>().state;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final status = StatusColors.of(context);

    final (title, subtitle) = switch (tracking.status) {
      TrackingStatus.stopped => (
          'Not tracking',
          'Locations are saved on this device and uploaded when online.',
        ),
      TrackingStatus.starting => ('Starting…', 'Checking location access.'),
      TrackingStatus.tracking => (
          'Tracking',
          tracking.useSimulation
              ? 'Recording a simulated route.'
              : 'Recording your device location.',
        ),
    };

    final lastFix =
        tracking.records.isEmpty ? null : tracking.records.first.recordedAt;
    final error = sync.snapshot.lastError;
    final nextRetry = sync.snapshot.nextRetryAt;

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Fixed height, so the card does not jump when uploads start.
          SizedBox(
            height: 3,
            child: sync.isSyncing
                ? const LinearProgressIndicator(minHeight: 3)
                : null,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 17, 20, 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _TrackingBadge(active: tracking.isTracking),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                sync.isOnline
                    ? Pill(
                        icon: Icons.wifi,
                        label: 'Online',
                        foreground: status.success,
                        background: status.successContainer,
                      )
                    : Pill(
                        icon: Icons.wifi_off,
                        label: 'Offline',
                        foreground: status.warning,
                        background: status.warningContainer,
                      ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: _Metric(
                      label: 'To upload',
                      value: '${sync.pendingCount}',
                      valueColor:
                          sync.pendingCount > 0 ? status.warning : null,
                    ),
                  ),
                  const VerticalDivider(width: 24),
                  Expanded(
                    child: _Metric(
                      label: 'Last fix',
                      value: formatTime(lastFix) ?? '—',
                    ),
                  ),
                  const VerticalDivider(width: 24),
                  Expanded(
                    child: _Metric(
                      label: 'Last sync',
                      value: sync.isSyncing
                          ? 'Syncing…'
                          : formatTime(sync.snapshot.lastSyncAt) ?? '—',
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: _ErrorBanner(error: error, nextRetry: nextRetry),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Divider(height: 1),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: MergeSemantics(
                    child: Row(
                      children: [
                        Switch(
                          // Locked while tracking; a plain disabled switch
                          // reads as "off" in dark mode, so show a lock.
                          thumbIcon: WidgetStateProperty.resolveWith(
                            (states) => states.contains(WidgetState.disabled)
                                ? const Icon(Icons.lock_outline)
                                : null,
                          ),
                          value: tracking.useSimulation,
                          onChanged: tracking.status == TrackingStatus.stopped
                              ? context.read<TrackingCubit>().setUseSimulation
                              : null,
                        ),
                        const SizedBox(width: 8),
                        const Flexible(
                          child: Text(
                            'Simulated GPS',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _SyncNowButton(state: sync),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrackingBadge extends StatelessWidget {
  const _TrackingBadge({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: active ? scheme.primary : scheme.surfaceContainerHighest,
      ),
      child: Icon(
        active ? Icons.gps_fixed : Icons.gps_off,
        color: active ? scheme.onPrimary : scheme.onSurfaceVariant,
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: valueColor,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.error, this.nextRetry});

  final String error;
  final DateTime? nextRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.bodySmall
        ?.copyWith(color: scheme.onErrorContainer);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 20, color: scheme.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Last error: $error', style: style),
                if (nextRetry != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Next retry at ${formatTime(nextRetry)}',
                    style: style?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncNowButton extends StatelessWidget {
  const _SyncNowButton({required this.state});

  final SyncState state;

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonalIcon(
      onPressed: state.isOnline && !state.isSyncing && state.pendingCount > 0
          ? context.read<SyncCubit>().syncNow
          : null,
      icon: const Icon(Icons.cloud_upload_outlined),
      label: const Text('Sync now'),
    );
  }
}
