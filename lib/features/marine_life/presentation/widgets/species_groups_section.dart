import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The heading over the groups of animals on the Species page (issue #5692):
/// they follow the species, and the note says why the totals leave them out.
class SpeciesGroupsHeading extends StatelessWidget {
  const SpeciesGroupsHeading({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s16,
        Spacing.s16,
        Spacing.s8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              l10n.marineLife_speciesPage_groupsTitle,
              style: theme.textTheme.titleSmall,
            ),
          ),
          Text(
            l10n.marineLife_speciesPage_groupsNote,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
