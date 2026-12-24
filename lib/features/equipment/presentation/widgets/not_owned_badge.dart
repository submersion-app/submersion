import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// "Not owned" on a dense row for gear the diver rented, borrowed or tried
/// (issue #3326): the item page's status chip, small enough for one line.
class NotOwnedBadge extends StatelessWidget {
  const NotOwnedBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(Radii.r4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Spacing.s6,
          vertical: Spacing.s2,
        ),
        child: Text(
          context.l10n.enum_equipmentStatus_notOwned,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
