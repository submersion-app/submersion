import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A short label on a tinted, rounded ground, as large as its text: a
/// species' rarity, or that an entry is a group.
class SpeciesLabelBadge extends StatelessWidget {
  const SpeciesLabelBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(Radii.r8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Spacing.s6,
          vertical: Spacing.s2,
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSecondaryContainer,
          ),
        ),
      ),
    );
  }
}

/// Says that an entry is a group of animals, not a species (issue #5692).
/// Drawn where a species shows its scientific name, which a group has none
/// of, so it keeps its own size at the start of whatever width it is given.
class SpeciesGroupBadge extends StatelessWidget {
  const SpeciesGroupBadge({super.key});

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    widthFactor: 1,
    heightFactor: 1,
    child: SpeciesLabelBadge(label: context.l10n.marineLife_groupBadge),
  );
}
