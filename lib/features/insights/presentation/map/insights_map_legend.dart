import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/map_corner_controls.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The legend's widest.
const double _maxWidth = 260;

/// The enabled layers' legend blocks, stacked in panel order in one card.
/// Scrolls when there are more blocks than fit [maxHeight].
///
/// When [collapsible] (a phone's map, where the card would cover much of
/// it) the legend starts as a round button that opens the card, and the
/// card carries a button that closes it again.
class InsightsMapLegend extends ConsumerWidget {
  const InsightsMapLegend({
    super.key,
    required this.maxHeight,
    this.collapsible = false,
  });

  final double maxHeight;
  final bool collapsible;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(enabledInsightsMapLayersProvider);
    final blocks = [
      for (final layer in kInsightsMapLayers)
        if (enabled.contains(layer.id)) ?layer.buildLegend(context),
    ];
    if (blocks.isEmpty) return const SizedBox.shrink();

    final l10n = context.l10n;
    final open = !collapsible || ref.watch(insightsMapLegendOpenProvider);
    void setOpen(bool value) =>
        ref.read(insightsMapLegendOpenProvider.notifier).state = value;

    if (!open) {
      return MapRoundControl(
        child: IconButton(
          tooltip: l10n.insights_map_legend_show,
          icon: const Icon(Icons.legend_toggle),
          onPressed: () => setOpen(true),
        ),
      );
    }

    final content = SingleChildScrollView(
      padding: const EdgeInsets.all(Spacing.s12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, block) in blocks.indexed) ...[
            if (i > 0) const SizedBox(height: Spacing.s12),
            block,
          ],
        ],
      ),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: _maxWidth, maxHeight: maxHeight),
      child: Card(
        key: const ValueKey('insights_map_legend'),
        child: collapsible
            ? Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Flexible(child: content),
                  IconButton(
                    tooltip: l10n.insights_map_legend_hide,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close),
                    onPressed: () => setOpen(false),
                  ),
                ],
              )
            : content,
      ),
    );
  }
}
