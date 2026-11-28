import 'package:flutter/material.dart';

import '../../domain/location_record.dart';
import '../theme.dart';
import 'format.dart';
import 'pill.dart';

class RecordTile extends StatelessWidget {
  const RecordTile({super.key, required this.record});

  final LocationRecord record;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final status = StatusColors.of(context);
    const tabular = [FontFeature.tabularFigures()];

    final (IconData icon, Color fg, Color bg, String label) = record.isSynced
        ? (
            Icons.cloud_done_outlined,
            status.success,
            status.successContainer,
            'Synced',
          )
        : record.isRetrying
            ? (
                Icons.sync_problem,
                scheme.error,
                scheme.errorContainer,
                'Retry ${record.attempts}',
              )
            : (
                Icons.cloud_upload_outlined,
                status.warning,
                status.warningContainer,
                'Pending',
              );

    final details = [
      formatTime(record.recordedAt)!,
      if (record.accuracy != null) '±${record.accuracy!.toStringAsFixed(0)} m',
      'id ${record.id.substring(0, 8)}',
    ].join(' · ');

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
              child: Icon(icon, size: 20, color: fg),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${record.latitude.toStringAsFixed(5)}, '
                    '${record.longitude.toStringAsFixed(5)}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: tabular,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    details,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontFeatures: tabular,
                    ),
                  ),
                  if (record.isRetrying && record.lastError != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      record.lastError!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.error),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Pill(label: label, foreground: fg, background: bg),
          ],
        ),
      ),
    );
  }
}
