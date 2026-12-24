import 'package:flutter/material.dart';

import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';

/// The strip's size.
const double _stripWidth = 200;
const double _stripHeight = 8;

/// A heat map's legend block: its layer's name over the low-to-high strip,
/// with a word under each end. The Dive density and Photo density layers
/// share one ramp (the heat map's shader fixes it), so each strip is titled
/// with its own layer. Under it, [notes] for what the layer counted but
/// could not place, as a record layer's block shows them.
class HeatLegendStrip extends StatelessWidget {
  const HeatLegendStrip({
    super.key,
    required this.title,
    required this.low,
    required this.high,
    this.notes = const [],
  });

  final String title;
  final String low;
  final String high;
  final List<String> notes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: textTheme.labelMedium),
        const SizedBox(height: Spacing.s4),
        Container(
          width: _stripWidth,
          height: _stripHeight,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.r4),
            gradient: const LinearGradient(colors: MapDataColors.densityRamp),
          ),
        ),
        const SizedBox(height: Spacing.s2),
        // The two ends' words under the strip, each free to wrap, so a long
        // translation never pushes the strip off the legend.
        SizedBox(
          width: _stripWidth,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(low, style: textTheme.bodySmall)),
              const SizedBox(width: Spacing.s8),
              Expanded(
                child: Text(
                  high,
                  style: textTheme.bodySmall,
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
        ),
        // No wider than the strip, so a long note wraps under it.
        for (final note in notes)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.s4),
            child: SizedBox(
              width: _stripWidth,
              child: Text(
                note,
                style: textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
