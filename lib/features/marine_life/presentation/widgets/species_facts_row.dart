import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/insights/domain/entities/species_insights.dart';
import 'package:submersion/features/marine_life/domain/species_rarity.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The facts under a species' hero (issues #5027, #5905): dives, sites,
/// first and last seen in one row of four cells, and its rarity badge
/// under them.
class SpeciesFactsRow extends ConsumerWidget {
  const SpeciesFactsRow({super.key, required this.insights, this.rarity});

  final SpeciesInsights insights;
  final SpeciesRarity? rarity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    if (insights.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          l10n.marineLife_speciesDetail_noSightings,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    final units = ref.watch(unitFormatterProvider);
    final rarity = this.rarity;
    final facts = [
      (l10n.marineLife_speciesDetail_divesLabel, '${insights.diveCount}'),
      (l10n.marineLife_speciesDetail_sitesLabel, '${insights.siteCount}'),
      (
        l10n.marineLife_speciesDetail_firstSeenLabel,
        units.formatDate(insights.firstSeen),
      ),
      (
        l10n.marineLife_speciesDetail_lastSeenLabel,
        units.formatDate(insights.lastSeen),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, (label, value)) in facts.indexed) ...[
                if (i > 0) const SizedBox(width: Spacing.s8),
                Expanded(
                  child: _Fact(label: label, value: value),
                ),
              ],
            ],
          ),
        ),
        if (rarity != null) ...[
          const SizedBox(height: Spacing.s8),
          Chip(
            label: Text(rarityLabel(l10n, rarity)),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(Radii.r12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Spacing.s8,
          vertical: Spacing.s8,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            // A long date in a narrow cell shrinks rather than wraps, so the
            // four cells keep one row.
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                value,
                maxLines: 1,
                style: theme.textTheme.titleSmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
