import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Horizontal row of category filter chips: "All" plus one chip per
/// [SpeciesCategory]. Tapping the selected category clears it back to All.
///
/// Shared by the catalog manager and the Species page so the two filter rows
/// cannot drift apart. The Species page passes [counts]: each chip then
/// carries its number, and a category with none is left out (issue #5905).
class SpeciesCategoryChips extends StatelessWidget {
  final SpeciesCategory? selected;
  final ValueChanged<SpeciesCategory?> onSelected;

  /// How many species each category's chip would show. When given, a
  /// category that is absent or at zero is not drawn, unless it is
  /// [selected]: that one stays, so it can be cleared.
  final Map<SpeciesCategory, int>? counts;

  /// Categories drawn with no number although [counts] has none: they hold
  /// groups of animals and no species (issue #5692).
  final Set<SpeciesCategory> uncounted;

  /// How many species All would show; drawn only with [counts], and left
  /// out when null.
  final int? allCount;

  /// A chip of the caller's own, after the categories.
  final Widget? trailing;

  const SpeciesCategoryChips({
    super.key,
    required this.selected,
    required this.onSelected,
    this.counts,
    this.uncounted = const {},
    this.allCount,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final counts = this.counts;
    final allLabel = l10n.marineLife_speciesManage_allFilter;
    final categories = [
      for (final category in SpeciesCategory.values)
        if (counts == null ||
            (counts[category] ?? 0) > 0 ||
            uncounted.contains(category) ||
            category == selected)
          category,
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s16,
        vertical: Spacing.s8,
      ),
      child: Row(
        children: [
          FilterChip(
            label: Text(
              counts == null || allCount == null
                  ? allLabel
                  : '$allLabel $allCount',
            ),
            selected: selected == null,
            onSelected: (_) => onSelected(null),
          ),
          for (final category in categories)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: Spacing.s8),
              child: FilterChip(
                label: Text(
                  counts == null || uncounted.contains(category)
                      ? category.localizedName(l10n)
                      : '${category.localizedName(l10n)} '
                            '${counts[category] ?? 0}',
                ),
                selected: selected == category,
                onSelected: (_) =>
                    onSelected(selected == category ? null : category),
              ),
            ),
          if (trailing case final trailing?)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: Spacing.s8),
              child: trailing,
            ),
        ],
      ),
    );
  }
}
