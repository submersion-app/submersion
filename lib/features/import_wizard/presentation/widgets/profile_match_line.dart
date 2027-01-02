import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/elapsed_duration_format.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Says that a duplicate was found by its depth profile, and how far the
/// downloading computer's clock is off against the logged dive's (issue
/// #6392).
class ProfileMatchLine extends StatelessWidget {
  const ProfileMatchLine({super.key, required this.clockOffset});

  /// Positive when the downloading computer's clock is ahead.
  final Duration clockOffset;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final color = theme.colorScheme.tertiary;
    final difference = formatElapsed(l10n, clockOffset.abs());
    final text = clockOffset.abs() < const Duration(minutes: 1)
        ? l10n.universalImport_profileMatch_sameClock
        : clockOffset.isNegative
        ? l10n.universalImport_profileMatch_clockBehind(difference)
        : l10n.universalImport_profileMatch_clockAhead(difference);
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s4),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Icon(Icons.show_chart, size: 14, color: color),
          ),
          const SizedBox(width: Spacing.s4),
          Flexible(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
