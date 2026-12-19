import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/marine_life/domain/seen_species_filter.dart';
import 'package:submersion/features/marine_life/domain/species_grouping.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The label of a grouping in the Group menu.
String groupByLabel(AppLocalizations l10n, SpeciesGroupBy by) => switch (by) {
  SpeciesGroupBy.none => l10n.marineLife_speciesPage_groupBy_none,
  SpeciesGroupBy.firstSeen => l10n.marineLife_speciesPage_groupBy_firstSeen,
  SpeciesGroupBy.trip => l10n.marineLife_speciesPage_groupBy_trip,
  SpeciesGroupBy.site => l10n.marineLife_speciesPage_groupBy_site,
};

/// The label of a sort order in the sort menu.
String sortLabel(AppLocalizations l10n, SeenSpeciesSort sort) => switch (sort) {
  SeenSpeciesSort.mostDives => l10n.marineLife_speciesPage_sort_mostDives,
  SeenSpeciesSort.recentlySeen => l10n.marineLife_speciesPage_sort_recentlySeen,
  SeenSpeciesSort.firstSeen => l10n.marineLife_speciesPage_sort_firstSeen,
  SeenSpeciesSort.name => l10n.marineLife_speciesPage_sort_name,
};

/// The row over the Species tiles (issue #5905): a sort menu and a group
/// menu that each say what they are and what they are set to, and the grid
/// or list switch. What is shown and how many is the chips' row above it.
class SpeciesBrowseControls extends StatelessWidget {
  const SpeciesBrowseControls({
    super.key,
    required this.groupBy,
    required this.grid,
    required this.sort,
    required this.onGroupBy,
    required this.onGrid,
    required this.onSort,
  });

  final SpeciesGroupBy groupBy;
  final bool grid;
  final SeenSpeciesSort sort;
  final ValueChanged<SpeciesGroupBy> onGroupBy;
  final ValueChanged<bool> onGrid;
  final ValueChanged<SeenSpeciesSort> onSort;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: Spacing.s12,
        end: Spacing.s4,
      ),
      child: Row(
        children: [
          // The two menus share what the switch leaves, so a small phone,
          // large text or a long translation shortens a label instead of
          // pushing the row off screen.
          Flexible(
            child: _LabelledMenu<SeenSpeciesSort>(
              key: const ValueKey('species_sort_menu'),
              label: l10n.marineLife_speciesPage_sortLabel(
                sortLabel(l10n, sort),
              ),
              tooltip: l10n.marineLife_speciesPage_sortTooltip,
              values: SeenSpeciesSort.values,
              selected: sort,
              labelOf: (s) => sortLabel(l10n, s),
              onSelected: onSort,
            ),
          ),
          Flexible(
            child: _LabelledMenu<SpeciesGroupBy>(
              key: const ValueKey('species_group_by_menu'),
              label: l10n.marineLife_speciesPage_groupLabel(
                groupBy == SpeciesGroupBy.none
                    ? l10n.marineLife_speciesPage_groupBy_noneShort
                    : groupByLabel(l10n, groupBy),
              ),
              tooltip: l10n.marineLife_speciesPage_groupByTooltip,
              values: SpeciesGroupBy.values,
              selected: groupBy,
              labelOf: (by) => groupByLabel(l10n, by),
              onSelected: onGroupBy,
            ),
          ),
          const Spacer(),
          IconButton(
            key: const ValueKey('species_view_toggle'),
            tooltip: grid
                ? l10n.marineLife_speciesPage_showList
                : l10n.marineLife_speciesPage_showCards,
            icon: Icon(grid ? Icons.view_list_outlined : Icons.grid_view),
            onPressed: () => onGrid(!grid),
          ),
        ],
      ),
    );
  }
}

/// A menu button that reads "Sort: Most dives": the setting's name, its
/// value and a drop-down arrow.
class _LabelledMenu<T> extends StatelessWidget {
  const _LabelledMenu({
    super.key,
    required this.label,
    required this.tooltip,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  final String label;
  final String tooltip;
  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopupMenuButton<T>(
      tooltip: tooltip,
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final value in values)
          CheckedPopupMenuItem(
            value: value,
            checked: value == selected,
            child: Text(labelOf(value)),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Spacing.s4,
          vertical: Spacing.s12,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge,
              ),
            ),
            const Icon(Icons.arrow_drop_down),
          ],
        ),
      ),
    );
  }
}
