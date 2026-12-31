import 'package:flutter/material.dart';

import 'package:submersion/core/theme/chart_tooltip_colors.dart';
import 'package:submersion/core/theme/spacing.dart';

/// A [Tooltip] on part of a chart, such as a tissue bar or a stretch of the
/// gas strip, in the colours of the chart readouts around it.
///
/// Material's own default is near-white in a dark theme (issue #6068).
class ChartTooltip extends StatelessWidget {
  final String message;

  /// How long the pointer rests before the popup opens; null for Material's
  /// default.
  final Duration? waitDuration;

  final Widget child;

  const ChartTooltip({
    super.key,
    required this.message,
    this.waitDuration,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: message,
      waitDuration: waitDuration,
      decoration: BoxDecoration(
        color: ChartTooltipColors.background,
        border: Border.all(color: ChartTooltipColors.outline),
        borderRadius: BorderRadius.circular(Radii.r6),
      ),
      textStyle: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(color: ChartTooltipColors.text),
      child: child,
    );
  }
}
