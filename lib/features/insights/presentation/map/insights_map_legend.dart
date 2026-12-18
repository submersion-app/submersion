import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';

/// The legend's widest.
const double _maxWidth = 260;

/// The enabled layers' legend blocks, stacked in panel order in one card.
/// Scrolls when there are more blocks than fit [maxHeight].
class InsightsMapLegend extends ConsumerWidget {
  const InsightsMapLegend({super.key, required this.maxHeight});

  final double maxHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(enabledInsightsMapLayersProvider);
    final blocks = [
      for (final layer in kInsightsMapLayers)
        if (enabled.contains(layer.id)) ?layer.buildLegend(context),
    ];
    if (blocks.isEmpty) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: _maxWidth, maxHeight: maxHeight),
      child: Card(
        key: const ValueKey('insights_map_legend'),
        child: SingleChildScrollView(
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
        ),
      ),
    );
  }
}
