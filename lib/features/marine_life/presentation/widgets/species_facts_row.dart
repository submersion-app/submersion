import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/insights/domain/entities/species_insights.dart';
import 'package:submersion/features/marine_life/domain/species_rarity.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The facts under a species' hero (issues #5027, #5905): dives, sites,
/// first and last seen, four cells to a row while their labels fit (two
/// by two, or one per row, when they would not), and its rarity badge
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
        LayoutBuilder(
          builder: (context, constraints) {
            final perRow = _cellsPerRow(context, constraints.maxWidth, [
              for (final (label, _) in facts) label,
            ]);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var start = 0; start < facts.length; start += perRow) ...[
                  if (start > 0) const SizedBox(height: Spacing.s8),
                  // The cells of a row as tall as its tallest.
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = start; i < start + perRow; i++) ...[
                          if (i > start) const SizedBox(width: Spacing.s8),
                          Expanded(
                            child: _Fact(
                              label: facts[i].$1,
                              value: facts[i].$2,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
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

  /// How many cells share a row [width] wide: four where every label fits
  /// whole in a quarter, else two, else one. A narrow phone, a long
  /// translation or a large text size stacks the cells rather than cutting
  /// a label to its first letters.
  static int _cellsPerRow(
    BuildContext context,
    double width,
    List<String> labels,
  ) {
    final painter = TextPainter(
      maxLines: 1,
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
    );
    final style = _Fact.labelStyle(context);
    var widest = 0.0;
    for (final label in labels) {
      painter
        ..text = TextSpan(text: label, style: style)
        ..layout();
      widest = math.max(widest, painter.width);
    }
    painter.dispose();
    final needed = widest.ceilToDouble() + _Fact.padding.horizontal;
    for (final count in const [4, 2]) {
      final cell = (width - Spacing.s8 * (count - 1)) / count;
      if (cell >= needed) return count;
    }
    return 1;
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  static const padding = EdgeInsets.all(Spacing.s8);

  /// The label's style as drawn: the ambient style merged with labelSmall.
  static TextStyle labelStyle(BuildContext context) {
    final theme = Theme.of(context);
    return DefaultTextStyle.of(context).style.merge(
      theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(Radii.r12),
      ),
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: labelStyle(context),
            ),
            // A long date shrinks rather than wraps: the cell is sized for
            // its label, and the date keeps one line.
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
