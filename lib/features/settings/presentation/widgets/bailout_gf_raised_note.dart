import 'package:flutter/material.dart';

import 'package:submersion/core/deco/bailout_gradient_factors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Says that the bailout's gradient factors are not the ones [asked] for,
/// because [normalLow] raised them (issue #5924). Nothing while they are.
class BailoutGfRaisedNote extends StatelessWidget {
  const BailoutGfRaisedNote({
    super.key,
    required this.asked,
    required this.normalLow,
  });

  final ({int low, int high}) asked;
  final int normalLow;

  @override
  Widget build(BuildContext context) {
    if (asked.low >= normalLow && asked.high >= normalLow) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final held = heldBailoutGf(
      low: asked.low,
      high: asked.high,
      normalLow: normalLow,
    );
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: Spacing.s8),
          Expanded(
            child: Text(
              context.l10n.settings_decompression_bailoutGf_raised(
                asked.low,
                asked.high,
                held.low,
                held.high,
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
