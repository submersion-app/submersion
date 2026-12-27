import 'package:flutter/material.dart';

import 'package:submersion/shared/widgets/size_reporter.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The control card docked over the top-right corner of `SiteTerrainPane`:
/// the host's [leadingActions] and the 3D view, then, with [ownActions], the
/// view from above, the appearance and, for a lake of the lake pack, the way
/// back to the start view ([onHome]).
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
    required this.onChartMode,
    required this.onSize,
    this.onHome,
  });

  final List<Widget> leadingActions;
  final bool ownActions;
  final bool chartMode;
  final VoidCallback onAppearance;

  /// Called with whether the terrain is to be seen from above.
  final ValueChanged<bool> onChartMode;
  final ValueChanged<Size> onSize;

  /// Null where the view has no camera to send home, or its own button.
  final VoidCallback? onHome;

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
              // One button per view, the current one selected: the mountain
              // is the 3D terrain wherever it is offered.
              IconButton(
                key: const ValueKey('seascapeTerrainButton'),
                icon: const Icon(Icons.terrain, size: 20),
                isSelected: !chartMode,
                tooltip: l10n.dive3d_seascape_orbitView,
                onPressed: () => onChartMode(false),
              ),
              if (ownActions) ...[
                IconButton(
                  key: const ValueKey('seascapeChartButton'),
                  icon: const Icon(Icons.grid_on, size: 20),
                  isSelected: chartMode,
                  tooltip: l10n.dive3d_seascape_chartView,
                  onPressed: () => onChartMode(true),
                ),
                IconButton(
                  key: const ValueKey('seascapeAppearanceButton'),
                  icon: const Icon(Icons.tune, size: 20),
                  tooltip: l10n.dive3d_seascape_viewSettings,
                  onPressed: onAppearance,
                ),
                if (onHome != null)
                  IconButton(
                    key: const ValueKey('seascapeHomeButton'),
                    icon: const Icon(Icons.home_outlined, size: 20),
                    tooltip: l10n.lakeMap_action_home,
                    onPressed: onHome,
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
