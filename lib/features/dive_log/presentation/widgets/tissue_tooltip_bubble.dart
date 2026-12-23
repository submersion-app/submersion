import 'package:flutter/material.dart';

import 'package:submersion/core/theme/chart_tooltip_colors.dart';
import 'package:submersion/core/theme/spacing.dart';

/// The hover bubble the tissue area chart and heat map show over a
/// compartment, holding the text from `tissueCompartmentTooltip`.
///
/// Dark in both themes, like every chart readout (see [ChartTooltipColors]).
class TissueTooltipBubble extends StatelessWidget {
  /// The compartment readout to show.
  final String message;

  const TissueTooltipBubble({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 4,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: ChartTooltipColors.outline),
        borderRadius: BorderRadius.circular(Radii.r6),
      ),
      color: ChartTooltipColors.background,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Text(
          message,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: ChartTooltipColors.text,
            fontSize: 11,
          ),
        ),
      ),
    );
  }
}
