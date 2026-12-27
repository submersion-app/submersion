import 'package:flutter/material.dart';

import 'package:submersion/shared/widgets/size_reporter.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The control card docked over the top-right corner of `SiteTerrainPane`:
/// the host's [leadingActions], then, with [ownActions], the pane's
/// appearance and chart-mode actions.
///
/// [onSize] reports the card's laid-out size, so the pane can lay its
/// top-left overlays out around it.
class SiteTerrainDock extends StatelessWidget {
  const SiteTerrainDock({
    super.key,
    required this.leadingActions,
    required this.ownActions,
    required this.chartMode,
    required this.onAppearance,
    required this.onToggleChart,
    required this.onSize,
  });

  final List<Widget> leadingActions;
  final bool ownActions;
  final bool chartMode;
  final VoidCallback onAppearance;
  final VoidCallback onToggleChart;
  final ValueChanged<Size> onSize;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SizeReporter(
      onChange: onSize,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ...leadingActions,
              if (ownActions) ...[
                IconButton(
                  key: const ValueKey('seascapeAppearanceButton'),
                  icon: const Icon(Icons.tune, size: 20),
                  tooltip: l10n.dive3d_seascape_appearance,
                  onPressed: onAppearance,
                ),
                IconButton(
                  key: const ValueKey('seascapeChartToggle'),
                  icon: Icon(
                    chartMode ? Icons.view_in_ar : Icons.map_outlined,
                    size: 20,
                  ),
                  tooltip: chartMode
                      ? l10n.dive3d_seascape_orbitView
                      : l10n.dive3d_seascape_chartView,
                  onPressed: onToggleChart,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
