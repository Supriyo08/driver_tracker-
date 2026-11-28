import 'package:flutter/material.dart';

import '../../data/connectivity/connectivity_monitor.dart';
import '../../data/remote/mock_location_api.dart';
import 'pill.dart';

/// Demo-only panel for showing offline, retry and duplicate handling without
/// airplane mode or a flaky real server. Not part of the production design:
/// it talks to the mock implementations directly.
class DemoControls extends StatefulWidget {
  const DemoControls({
    super.key,
    required this.connectivity,
    required this.mockApi,
  });

  final OverridableConnectivityMonitor connectivity;
  final MockLocationApi mockApi;

  @override
  State<DemoControls> createState() => _DemoControlsState();
}

class _DemoControlsState extends State<DemoControls> {
  static const _flakyRate = 0.4;

  @override
  Widget build(BuildContext context) {
    final api = widget.mockApi;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      child: ExpansionTile(
        // The card already draws the outline; no extra borders when expanded.
        shape: const Border(),
        collapsedShape: const Border(),
        leading: Icon(Icons.science_outlined, color: scheme.primary),
        title: const Text('Demo controls'),
        subtitle: Text(
          'Mock backend: simulate offline, errors and lost responses',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Simulate offline'),
            subtitle: const Text('Overrides real connectivity'),
            value: widget.connectivity.forcedOffline,
            onChanged: (v) =>
                setState(() => widget.connectivity.setForcedOffline(v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Flaky server'),
            subtitle: Text('${(_flakyRate * 100).round()}% of requests fail'),
            value: api.failureRate > 0,
            onChanged: (v) =>
                setState(() => api.failureRate = v ? _flakyRate : 0),
          ),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            onPressed: () {
              api.dropNextResponse = true;
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text(
                  'Next upload will be stored but its response dropped.',
                ),
              ));
            },
            icon: const Icon(Icons.call_missed_outgoing),
            label: const Text('Lose next response'),
          ),
          const SizedBox(height: 16),
          Text(
            'Mock server',
            style: theme.textTheme.labelMedium
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          ValueListenableBuilder<MockServerStats>(
            valueListenable: api.stats,
            builder: (context, s, _) {
              Widget stat(String text) => Pill(
                    label: text,
                    foreground: scheme.onSurfaceVariant,
                    background: scheme.surfaceContainerHighest,
                  );
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  stat('${s.stored} stored'),
                  stat('${s.requests} requests'),
                  stat('${s.duplicatesIgnored} duplicates ignored'),
                  stat('${s.failuresInjected} failures injected'),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
