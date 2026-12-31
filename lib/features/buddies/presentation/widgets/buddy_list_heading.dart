import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// A plain heading between buddy rows, such as "Favorites", in the Buddies
/// list and the "Add buddy" picker. Unlike a group's header it does not fold.
class BuddyListHeading extends StatelessWidget {
  const BuddyListHeading(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // A node of its own: in the list it is part of the first row under it,
    // and would otherwise be read as part of that row's button.
    return Semantics(
      container: true,
      header: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Spacing.s16,
          Spacing.s12,
          Spacing.s16,
          Spacing.s4,
        ),
        child: Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}
