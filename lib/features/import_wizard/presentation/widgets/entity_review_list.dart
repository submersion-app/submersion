import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/domain/models/incoming_dive_data.dart';
import 'package:submersion/features/dive_import/domain/services/dive_matcher.dart';
import 'package:submersion/core/presentation/widgets/dive_sparkline.dart';
import 'package:submersion/core/theme/foreground_on.dart';
import 'package:submersion/features/import_wizard/domain/models/duplicate_action.dart';
import 'package:submersion/features/import_wizard/domain/models/entity_match_result.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/import_wizard/presentation/providers/import_wizard_providers.dart'
    show DiveReviewSortField;
import 'package:submersion/features/import_wizard/presentation/widgets/duplicate_action_card.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/import_target_chip.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/import_trip_line.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/needs_decision_pill.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A scrollable review list for a single entity type.
///
/// Displays non-duplicate items as selectable checkboxes and duplicate items
/// as [DuplicateActionCard] widgets for per-item action selection.
///
/// Order: likely duplicates (score >= 0.7), then possible duplicates
/// (score >= 0.5), then non-duplicates. Duplicates appear first so rows
/// needing a user decision aren't buried beneath clean imports.

class EntityReviewList extends StatefulWidget {
  /// The entity group containing items, duplicate indices, and match results.
  final EntityGroup group;

  /// Indices of non-duplicate items that are currently selected.
  final Set<int> selectedIndices;

  /// User-chosen action per duplicate item index.
  final Map<int, DuplicateAction> duplicateActions;

  /// Which action buttons to show inside each [DuplicateActionCard].
  final Set<DuplicateAction> availableActions;

  /// Indices of duplicate items still awaiting an explicit user decision.
  ///
  /// Drives pending-first sorting inside each duplicate section, visual
  /// pending state on the duplicate cards, and the visibility of the bulk
  /// action row.
  final Set<int> pendingIndices;

  /// Called when the user toggles a non-duplicate item's checkbox.
  final ValueChanged<int> onToggleSelection;

  /// Called when the user changes the action for a duplicate item.
  final void Function(int index, DuplicateAction action)
  onDuplicateActionChanged;

  /// Called when the user Shift-clicks to select a range.
  final void Function(Set<int> indices, bool select)? onSetSelections;

  /// Called when the user taps a bulk action button.
  final void Function(DuplicateAction action) onBulkAction;

  /// Called when the user taps "Select All".
  final VoidCallback onSelectAll;

  /// Called when the user taps "Deselect All".
  final VoidCallback onDeselectAll;

  /// Returns the matched existing dive ID for a duplicate item at [index].
  final String Function(int index) existingDiveIdForIndex;

  /// Optional projected dive numbers keyed by item index.
  ///
  /// When provided, each row shows a `#N` badge indicating the dive number
  /// that will be assigned on import. Only meaningful for dive entity lists.
  final Map<int, int>? projectedDiveNumbers;

  /// Which field to sort the non-duplicate rows by, and a callback to change
  /// it. Both null (the default) hides the sort control entirely and leaves
  /// non-duplicate rows in their original order — used for non-dive tabs,
  /// where date/depth/duration don't apply.
  final DiveReviewSortField? sortField;

  /// Sort direction for [sortField]. Ignored when [sortField] is null.
  final bool sortAscending;

  /// Called when the user picks a sort field from the sort menu, including
  /// re-picking the active field to flip its direction.
  final ValueChanged<DiveReviewSortField>? onSortFieldChanged;

  /// Label of the planned dive a fill row targets (issue #2002); null for
  /// other rows or when the caller does not resolve labels.
  final String? Function(int index)? plannedDiveLabelForIndex;

  /// Opens the planned-dive picker for a fill row.
  final void Function(int index)? onChangeFillTarget;

  /// Name of the trip a dive row will be saved in (issue #3022); null for a
  /// row that joins none or when the caller does not resolve trips.
  final String? Function(int index)? tripNameForIndex;

  const EntityReviewList({
    super.key,
    required this.group,
    required this.selectedIndices,
    required this.duplicateActions,
    required this.availableActions,
    this.pendingIndices = const {},
    required this.onToggleSelection,
    required this.onDuplicateActionChanged,
    this.onSetSelections,
    this.onBulkAction = _noopBulkAction,
    required this.onSelectAll,
    required this.onDeselectAll,
    required this.existingDiveIdForIndex,
    this.projectedDiveNumbers,
    this.sortField,
    this.sortAscending = false,
    this.onSortFieldChanged,
    this.plannedDiveLabelForIndex,
    this.onChangeFillTarget,
    this.tripNameForIndex,
  });

  static void _noopBulkAction(DuplicateAction _) {}

  @override
  State<EntityReviewList> createState() => _EntityReviewListState();
}

class _EntityReviewListState extends State<EntityReviewList> {
  int? _lastToggledIndex;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;

    final autoSkipIndices = widget.group.autoSkipIndices ?? const <int>{};

    final nonDuplicateIndices = _applySort(
      _nonDuplicateIndices().where((i) => !autoSkipIndices.contains(i)),
    );
    final likelyDuplicateIndices = _sortedDuplicateIndices(
      minScore: 0.7,
    ).where((i) => !autoSkipIndices.contains(i)).toList();
    final possibleDuplicateIndices = _sortedDuplicateIndices(
      minScore: 0.5,
      maxScore: 0.7,
    ).where((i) => !autoSkipIndices.contains(i)).toList();
    final unscoredDuplicateIndices = _unscoredDuplicateIndices()
        .where((i) => !autoSkipIndices.contains(i))
        .toList();

    final totalItems = widget.group.items.length;
    final duplicateCount = widget.group.duplicateIndices.length;
    final nonDuplicateCount = totalItems - duplicateCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header row. A Wrap, not a Row: on a phone the buttons left the
        // count a sliver a few letters wide, so they move to a line of their
        // own when the two do not fit side by side, and wrap among themselves
        // at large text sizes (#3110).
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 4,
            children: [
              Text(
                _itemCountText(
                  l10n,
                  nonDuplicateCount,
                  duplicateCount,
                  widget.selectedIndices.length,
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (widget.sortField != null &&
                      widget.onSortFieldChanged != null)
                    _SortMenuButton(
                      sortField: widget.sortField!,
                      sortAscending: widget.sortAscending,
                      onSortFieldChanged: widget.onSortFieldChanged!,
                    ),
                  TextButton(
                    onPressed: widget.onSelectAll,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(l10n.universalImport_action_selectAll),
                  ),
                  TextButton(
                    onPressed: widget.onDeselectAll,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(l10n.universalImport_action_deselectAll),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Bulk action row (only when there are pending duplicates).
        if (widget.pendingIndices.isNotEmpty)
          _BulkActionRow(
            isDiveTab: _isDiveTab(),
            pendingCount: widget.pendingIndices.length,
            matchableConsolidateCount: _matchableConsolidateCount(),
            replaceableCount: _replaceableCount(),
            availableActions: widget.availableActions,
            onBulkAction: widget.onBulkAction,
          ),

        // Scored duplicates (dives with matchResults) appear first so rows
        // that need user attention are at the top of the tab.
        if (likelyDuplicateIndices.isNotEmpty) ...[
          _SectionLabel(
            label: l10n.universalImport_section_potentialDuplicates,
            color: colorScheme.error,
          ),
          for (final index in likelyDuplicateIndices)
            _buildDuplicateCard(index),
        ],

        if (possibleDuplicateIndices.isNotEmpty) ...[
          _SectionLabel(
            label: l10n.universalImport_section_possibleDuplicates,
            color: Colors.orange,
          ),
          for (final index in possibleDuplicateIndices)
            _buildDuplicateCard(index),
        ],

        // Unscored duplicates (non-dive entities without matchResults)
        if (unscoredDuplicateIndices.isNotEmpty) ...[
          _SectionLabel(
            label: l10n.universalImport_section_potentialDuplicates,
            color: colorScheme.error,
          ),
          for (final index in unscoredDuplicateIndices)
            _buildEntityDuplicateCard(index),
        ],

        // Non-duplicate items (no conflicts — listed after duplicates so the
        // rows requiring decisions aren't buried beneath clean imports).
        if (nonDuplicateIndices.isNotEmpty) ...[
          for (final index in nonDuplicateIndices)
            _NonDuplicateRow(
              item: widget.group.items[index],
              index: index,
              isSelected: widget.selectedIndices.contains(index),
              onToggle: () {
                final isShiftPressed = HardwareKeyboard
                    .instance
                    .logicalKeysPressed
                    .any(
                      (k) =>
                          k == LogicalKeyboardKey.shiftLeft ||
                          k == LogicalKeyboardKey.shiftRight,
                    );
                final isSelecting = !widget.selectedIndices.contains(index);

                if (isShiftPressed &&
                    _lastToggledIndex != null &&
                    widget.onSetSelections != null) {
                  final startIndex = nonDuplicateIndices.indexOf(
                    _lastToggledIndex!,
                  );
                  final endIndex = nonDuplicateIndices.indexOf(index);
                  if (startIndex != -1 && endIndex != -1) {
                    final start = startIndex < endIndex ? startIndex : endIndex;
                    final end = startIndex < endIndex ? endIndex : startIndex;
                    final range = nonDuplicateIndices
                        .sublist(start, end + 1)
                        .toSet();
                    widget.onSetSelections!(range, isSelecting);
                  } else {
                    widget.onToggleSelection(index);
                  }
                } else {
                  widget.onToggleSelection(index);
                }
                _lastToggledIndex = index;
              },
              projectedDiveNumber: widget.projectedDiveNumbers?[index],
              tripName: widget.tripNameForIndex?.call(index),
            ),
        ],

        // Auto-skipped items (e.g. dives at or before the diver's first-sync
        // cutoff): collapsed by default behind a single summary row so a
        // long tail of already-logged dives doesn't bury the rows that need
        // attention. Expanding reveals each item via the same row widget
        // used above, so action changes keep working unchanged.
        if (autoSkipIndices.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                leading: const Icon(Icons.history),
                title: Text(
                  context.l10n.importWizard_review_olderDivesSkipped(
                    autoSkipIndices.length,
                  ),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                children: [
                  for (final index in autoSkipIndices.toList()..sort())
                    _buildRowForIndex(index),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// Builds the appropriate row widget for a single item [index], reusing
  /// the exact same per-item widgets the main list sections use above.
  ///
  /// Dispatches by data shape rather than by list membership so it works
  /// identically whether called from the main sections or from inside the
  /// auto-skipped summary's [ExpansionTile]: scored dive duplicates render
  /// as a [DuplicateActionCard], unscored entity duplicates render as an
  /// [_EntityDuplicateCard], and everything else renders as a
  /// [_NonDuplicateRow].
  Widget _buildRowForIndex(int index) {
    if (widget.group.duplicateIndices.contains(index)) {
      final matchResults = widget.group.matchResults;
      if (matchResults != null && matchResults[index] != null) {
        return _buildDuplicateCard(index);
      }
      return _buildEntityDuplicateCard(index);
    }
    return _NonDuplicateRow(
      item: widget.group.items[index],
      index: index,
      isSelected: widget.selectedIndices.contains(index),
      onToggle: () => widget.onToggleSelection(index),
      projectedDiveNumber: widget.projectedDiveNumbers?[index],
      tripName: widget.tripNameForIndex?.call(index),
    );
  }

  Widget _buildDuplicateCard(int index) {
    final item = widget.group.items[index];
    final matchResult = widget.group.matchResults![index]!;
    // Pass the user's chosen action verbatim — including `null`, which means
    // the user has not yet decided. Falling back to a default here would
    // contradict the "Needs decision" pending state and pre-highlight a
    // button the user did not pick.
    final action = widget.duplicateActions[index];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: DuplicateActionCard(
        item: item,
        matchResult: matchResult,
        selectedAction: action,
        availableActions: widget.availableActions,
        onActionChanged: (a) => widget.onDuplicateActionChanged(index, a),
        existingDiveId: widget.existingDiveIdForIndex(index),
        projectedDiveNumber: widget.projectedDiveNumbers?[index],
        isPending: widget.pendingIndices.contains(index),
        plannedDiveLabel: widget.plannedDiveLabelForIndex?.call(index),
        onChangeFillTarget: widget.onChangeFillTarget == null
            ? null
            : () => widget.onChangeFillTarget!(index),
        tripName: widget.tripNameForIndex?.call(index),
        inBatchPartner: _inBatchPartner(matchResult),
      ),
    );
  }

  /// The other copy's dive data when [match] is another row of this import.
  IncomingDiveData? _inBatchPartner(DiveMatchResult match) {
    final partner = match.inBatchIndex;
    final items = widget.group.items;
    if (partner == null || partner < 0 || partner >= items.length) return null;
    return items[partner].diveData;
  }

  List<int> _nonDuplicateIndices() {
    return [
      for (int i = 0; i < widget.group.items.length; i++)
        if (!widget.group.duplicateIndices.contains(i)) i,
    ];
  }

  /// Sorts [indices] by [widget.sortField] (date/depth/duration, read off each
  /// item's [EntityItem.diveData]) when a sort field is set; otherwise
  /// returns them unchanged.
  ///
  /// Items missing the sorted-by field always sink to the end, regardless of
  /// direction, rather than being placed arbitrarily by a null comparison.
  List<int> _applySort(Iterable<int> indices) {
    final field = widget.sortField;
    if (field == null) return indices.toList();

    double? valueFor(int index) {
      final data = widget.group.items[index].diveData;
      return switch (field) {
        DiveReviewSortField.date =>
          data?.startTime?.millisecondsSinceEpoch.toDouble(),
        DiveReviewSortField.depth => data?.maxDepth,
        DiveReviewSortField.duration => data?.durationSeconds?.toDouble(),
      };
    }

    final withValue = <int>[];
    final withoutValue = <int>[];
    for (final i in indices) {
      (valueFor(i) == null ? withoutValue : withValue).add(i);
    }

    withValue.sort((a, b) {
      final cmp = valueFor(a)!.compareTo(valueFor(b)!);
      return widget.sortAscending ? cmp : -cmp;
    });

    return [...withValue, ...withoutValue];
  }

  /// Returns duplicate indices filtered by score range.
  ///
  /// Pending-review indices are emitted first (preserving their
  /// enumeration order from [widget.group.duplicateIndices]). The remaining
  /// non-pending indices are then sorted descending by match score.
  List<int> _sortedDuplicateIndices({
    required double minScore,
    double maxScore = double.infinity,
  }) {
    final matchResults = widget.group.matchResults;
    if (matchResults == null) return const [];

    final all = <int>[];
    for (final index in widget.group.duplicateIndices) {
      final result = matchResults[index];
      if (result == null) continue;
      if (result.score >= minScore && result.score < maxScore) {
        all.add(index);
      }
    }

    final pendingFirst = all.where(widget.pendingIndices.contains).toList();
    final rest = all.where((i) => !widget.pendingIndices.contains(i)).toList();
    rest.sort((a, b) {
      final scoreA = matchResults[a]?.score ?? 0;
      final scoreB = matchResults[b]?.score ?? 0;
      return scoreB.compareTo(scoreA);
    });

    return [...pendingFirst, ...rest];
  }

  /// Returns duplicate indices that have no match score (non-dive entities).
  ///
  /// Pending-review indices are emitted first, in ascending index order; the
  /// remaining non-pending indices follow in ascending index order.
  List<int> _unscoredDuplicateIndices() {
    final matchResults = widget.group.matchResults;
    if (matchResults != null) {
      // Entities with matchResults are handled by _sortedDuplicateIndices.
      return const [];
    }
    final sorted = widget.group.duplicateIndices.toList()..sort();
    final pendingFirst = sorted.where(widget.pendingIndices.contains).toList();
    final rest = sorted
        .where((i) => !widget.pendingIndices.contains(i))
        .toList();
    return [...pendingFirst, ...rest];
  }

  Widget _buildEntityDuplicateCard(int index) {
    final item = widget.group.items[index];
    // Pass the user's chosen action verbatim — `null` means "not yet decided"
    // and is rendered as a pending row with no pre-selected button.
    final action = widget.duplicateActions[index];
    final entityMatch = widget.group.entityMatches?[index];

    return _EntityDuplicateCard(
      item: item,
      entityMatch: entityMatch,
      selectedAction: action,
      onActionChanged: (a) => widget.onDuplicateActionChanged(index, a),
      availableActions: widget.availableActions,
      isPending: widget.pendingIndices.contains(index),
    );
  }

  /// Whether this widget.group represents the dive tab.
  ///
  /// A widget.group is a "dive tab" if at least one item carries dive data. This
  /// controls the bulk-action label variant (Import all as new vs Import all).
  bool _isDiveTab() {
    if (widget.group.items.isEmpty) return false;
    return widget.group.items.any((item) => item.diveData != null);
  }

  /// Number of pending rows a bulk Replace source reaches, as
  /// `ImportWizardNotifier.applyBulkAction` picks them.
  int _replaceableCount() => widget.pendingIndices
      .where((i) => widget.group.matchResults?[i]?.canReplaceSource ?? true)
      .length;

  /// Number of pending rows eligible for bulk consolidation.
  ///
  /// Mirrors the predicate in `ImportWizardNotifier.applyBulkAction`: a row
  /// qualifies only when its match score is high enough (>= 0.7) AND it is not
  /// a `matchedExistingSource` re-download (exact-source hits are never valid
  /// consolidate targets). Keeping the two in sync ensures the displayed count
  /// and button enablement match what a bulk tap actually consolidates.
  int _matchableConsolidateCount() {
    final matchResults = widget.group.matchResults;
    if (matchResults == null) return 0;
    return widget.pendingIndices.where((i) {
      final match = matchResults[i];
      return match != null &&
          match.score >= 0.7 &&
          !match.matchedExistingSource &&
          match.inBatchIndex == null;
    }).length;
  }

  String _itemCountText(
    AppLocalizations l10n,
    int nonDuplicates,
    int duplicates,
    int selectedCount,
  ) {
    final parts = <String>[];
    if (nonDuplicates > 0) {
      parts.add(
        l10n.universalImport_label_xOfYSelected(selectedCount, nonDuplicates),
      );
    }
    if (duplicates > 0) {
      parts.add(l10n.universalImport_count_duplicates(duplicates));
    }
    return parts.join(' \u00b7 ');
  }
}

/// Sort control for the dive tab's non-duplicate rows.
///
/// Shows the active field with a direction arrow; picking the active field
/// again (via [widget.onSortFieldChanged]) flips the arrow instead of no-opping.
class _SortMenuButton extends StatelessWidget {
  final DiveReviewSortField sortField;
  final bool sortAscending;
  final ValueChanged<DiveReviewSortField> onSortFieldChanged;

  const _SortMenuButton({
    required this.sortField,
    required this.sortAscending,
    required this.onSortFieldChanged,
  });

  String _fieldLabel(BuildContext context, DiveReviewSortField field) {
    final l10n = context.l10n;
    return switch (field) {
      DiveReviewSortField.date => l10n.importWizard_review_sortByDate,
      DiveReviewSortField.depth => l10n.importWizard_review_sortByDepth,
      DiveReviewSortField.duration => l10n.importWizard_review_sortByDuration,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return PopupMenuButton<DiveReviewSortField>(
      tooltip: context.l10n.importWizard_review_sortTooltip,
      onSelected: onSortFieldChanged,
      itemBuilder: (context) => [
        for (final field in DiveReviewSortField.values)
          PopupMenuItem(
            value: field,
            child: Row(
              children: [
                Expanded(child: Text(_fieldLabel(context, field))),
                if (field == sortField)
                  Icon(
                    sortAscending ? Icons.arrow_upward : Icons.arrow_downward,
                    size: 16,
                    color: colorScheme.primary,
                  ),
              ],
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              sortAscending ? Icons.arrow_upward : Icons.arrow_downward,
              size: 16,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Text(
              _fieldLabel(context, sortField),
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NonDuplicateRow extends StatelessWidget {
  final EntityItem item;
  final int index;
  final bool isSelected;
  final VoidCallback onToggle;
  final int? projectedDiveNumber;
  final String? tripName;

  const _NonDuplicateRow({
    required this.item,
    required this.index,
    required this.isSelected,
    required this.onToggle,
    this.projectedDiveNumber,
    this.tripName,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return InkWell(
      onTap: onToggle,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            // Checkbox
            Checkbox(
              value: isSelected,
              onChanged: (_) => onToggle(),
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            const SizedBox(width: 4),
            // Optional icon
            if (item.icon != null) ...[
              Icon(item.icon, size: 20, color: colorScheme.onSurfaceVariant),
              const SizedBox(width: 12),
            ],
            // Dive number badge (centered vertically between title and subtitle)
            if (projectedDiveNumber != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '#$projectedDiveNumber',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            // Title + subtitle column
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: theme.textTheme.bodyMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (item.subtitle.isNotEmpty)
                    Text(
                      item.subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  if (tripName case final trip?) ImportTripLine(tripName: trip),
                  if (item.target case final target?)
                    ImportTargetChip(target: target),
                ],
              ),
            ),
            // Dive profile sparkline (only when profile data exists)
            if (item.diveData != null && item.diveData!.profile.isNotEmpty) ...[
              const SizedBox(width: 4),
              DiveSparkline(profile: item.diveData!.profile),
            ],
            const SizedBox(width: 8),
            // Import/Skip badge
            if (isSelected)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.green, width: 1),
                ),
                child: Text(
                  context.l10n.universalImport_entityAction_importBadge,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.green,
                    fontWeight: FontWeight.bold,
                    fontSize: 10,
                  ),
                ),
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: colorScheme.onSurface.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: colorScheme.onSurface.withValues(alpha: 0.2),
                    width: 1,
                  ),
                ),
                child: Text(
                  context.l10n.universalImport_entityAction_skipBadge,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurface.withValues(alpha: 0.4),
                    fontWeight: FontWeight.bold,
                    fontSize: 10,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// An expandable card for a non-dive duplicate entity.
///
/// Collapsed state shows the entity name, subtitle, action badge, and a
/// chevron to expand. Expanded state adds a two-column comparison table
/// showing existing vs incoming field values, plus Skip/Import action buttons.
class _EntityDuplicateCard extends StatefulWidget {
  final EntityItem item;
  final EntityMatchResult? entityMatch;

  /// The action chosen for this row, or `null` when the user has not yet
  /// decided. Null suppresses the action badge in the collapsed header and
  /// leaves both action buttons outlined in the expanded panel.
  final DuplicateAction? selectedAction;
  final ValueChanged<DuplicateAction> onActionChanged;

  /// Which action buttons the expanded comparison panel may offer.
  final Set<DuplicateAction> availableActions;

  /// Whether this row still needs an explicit user decision.
  ///
  /// When true the card renders a warning-colored 1.5-px border and a
  /// [NeedsDecisionPill] in its header.
  final bool isPending;

  const _EntityDuplicateCard({
    required this.item,
    required this.entityMatch,
    required this.selectedAction,
    required this.onActionChanged,
    required this.availableActions,
    this.isPending = false,
  });

  @override
  State<_EntityDuplicateCard> createState() => _EntityDuplicateCardState();
}

class _EntityDuplicateCardState extends State<_EntityDuplicateCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final isImporting = widget.selectedAction == DuplicateAction.importAsNew;
    // When [selectedAction] is null (row pending a decision) we fall back to
    // the tertiary warning colour so the border reads as "undecided" rather
    // than implying a skip. The pending branch below also uses tertiary, so
    // this fallback only matters for the rare non-pending-null case.
    final Color borderColor = switch (widget.selectedAction) {
      null => colorScheme.tertiary,
      DuplicateAction.importAsNew => Colors.green,
      DuplicateAction.consolidate => colorScheme.primary,
      DuplicateAction.replaceSource => Colors.blue.shade700,
      DuplicateAction.fillPlanned => colorScheme.tertiary,
      DuplicateAction.skip => colorScheme.error,
    };

    final BorderSide borderSide = widget.isPending
        ? BorderSide(color: colorScheme.tertiary, width: 1.5)
        : BorderSide(color: borderColor, width: 1.5);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Card(
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: borderSide,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Collapsed header
            InkWell(
              borderRadius: widget.entityMatch != null
                  ? const BorderRadius.vertical(top: Radius.circular(12))
                  : BorderRadius.circular(12),
              onTap: widget.entityMatch != null
                  ? () => setState(() => _expanded = !_expanded)
                  : () => widget.onActionChanged(
                      // First tap on an undecided row (null) defaults to
                      // importAsNew; otherwise toggle between the two states.
                      isImporting
                          ? DuplicateAction.skip
                          : DuplicateAction.importAsNew,
                    ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    // Icon
                    if (widget.item.icon != null) ...[
                      Icon(
                        widget.item.icon,
                        size: 20,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 12),
                    ],
                    // Title + subtitle
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.item.title,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (widget.item.subtitle.isNotEmpty)
                            Text(
                              widget.item.subtitle,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          if (widget.item.target case final target?)
                            ImportTargetChip(target: target),
                        ],
                      ),
                    ),
                    // Needs-decision pill — only shown when this row is pending.
                    if (widget.isPending) ...[
                      const SizedBox(width: 8),
                      NeedsDecisionPill(colorScheme: colorScheme),
                    ],
                    // Action badge — suppressed when no decision has been made.
                    if (widget.selectedAction != null) ...[
                      const SizedBox(width: 8),
                      _SimpleActionBadge(action: widget.selectedAction!),
                    ],
                    // Expand/collapse chevron (only when comparison data exists)
                    if (widget.entityMatch != null) ...[
                      const SizedBox(width: 4),
                      Icon(
                        _expanded ? Icons.expand_less : Icons.expand_more,
                        size: 20,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            // Expanded comparison
            if (_expanded && widget.entityMatch != null)
              _EntityComparisonPanel(
                entityMatch: widget.entityMatch!,
                selectedAction: widget.selectedAction,
                onActionChanged: widget.onActionChanged,
                availableActions: widget.availableActions,
                isPending: widget.isPending,
              ),
          ],
        ),
      ),
    );
  }
}

/// The expanded comparison panel showing existing vs incoming fields.
class _EntityComparisonPanel extends StatelessWidget {
  final EntityMatchResult entityMatch;

  /// The currently selected action, or `null` when the row is still pending a
  /// decision. Null leaves both action buttons outlined (no pre-highlight).
  final DuplicateAction? selectedAction;
  final ValueChanged<DuplicateAction> onActionChanged;

  /// Which action buttons to render. Filtered per entity type by the adapter
  /// so a tab never offers an action whose import path would drop the row.
  final Set<DuplicateAction> availableActions;

  /// Whether the enclosing row still needs an explicit user decision.
  ///
  /// When `true` AND [selectedAction] is `null`, a "Choose an action" label
  /// is rendered above the action-button row.
  final bool isPending;

  const _EntityComparisonPanel({
    required this.entityMatch,
    required this.selectedAction,
    required this.onActionChanged,
    required this.availableActions,
    this.isPending = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    // Collect all field labels from both maps to handle asymmetric data.
    final labels = <String>{
      ...entityMatch.existingFields.keys,
      ...entityMatch.incomingFields.keys,
    };

    final showChooseLabel = isPending && selectedAction == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 1),
        // Column headers
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              const SizedBox(width: 80),
              Expanded(
                child: Text(
                  context.l10n.universalImport_compare_existing,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              Expanded(
                child: Text(
                  context.l10n.universalImport_compare_incoming,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
        // Field rows
        for (final label in labels)
          _ComparisonRow(
            label: label,
            existingValue: entityMatch.existingFields[label],
            incomingValue: entityMatch.incomingFields[label],
          ),
        // Action buttons — match dive card style
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showChooseLabel)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    context.l10n.universalImport_pending_chooseAction,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colorScheme.tertiary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              Wrap(
                alignment: WrapAlignment.start,
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (availableActions.contains(DuplicateAction.consolidate))
                    _EntityActionButton(
                      label: context
                          .l10n
                          .universalImport_entityAction_linkExisting,
                      subtitle: context
                          .l10n
                          .universalImport_entityAction_linkExistingSubtitle,
                      isSelected: selectedAction == DuplicateAction.consolidate,
                      color: colorScheme.primary,
                      onPressed: () =>
                          onActionChanged(DuplicateAction.consolidate),
                    ),
                  if (availableActions.contains(DuplicateAction.skip))
                    _EntityActionButton(
                      label: context.l10n.universalImport_entityAction_skip,
                      subtitle: context
                          .l10n
                          .universalImport_entityAction_skipSubtitle,
                      isSelected: selectedAction == DuplicateAction.skip,
                      color: colorScheme.error,
                      onPressed: () => onActionChanged(DuplicateAction.skip),
                    ),
                  if (availableActions.contains(DuplicateAction.importAsNew))
                    _EntityActionButton(
                      label:
                          context.l10n.universalImport_entityAction_importAsNew,
                      subtitle: context
                          .l10n
                          .universalImport_entityAction_importAsNewSubtitle,
                      isSelected: selectedAction == DuplicateAction.importAsNew,
                      color: Colors.green.shade700,
                      onPressed: () =>
                          onActionChanged(DuplicateAction.importAsNew),
                    ),
                  if (availableActions.contains(DuplicateAction.replaceSource))
                    _EntityActionButton(
                      label: context
                          .l10n
                          .universalImport_entityAction_replaceExisting,
                      subtitle: context
                          .l10n
                          .universalImport_entityAction_replaceExistingSubtitle,
                      isSelected:
                          selectedAction == DuplicateAction.replaceSource,
                      color: Colors.blue.shade700,
                      onPressed: () =>
                          onActionChanged(DuplicateAction.replaceSource),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A single row in the comparison table.
class _ComparisonRow extends StatelessWidget {
  final String label;
  final String? existingValue;
  final String? incomingValue;

  const _ComparisonRow({
    required this.label,
    required this.existingValue,
    required this.incomingValue,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final existing = existingValue ?? '';
    final incoming = incomingValue ?? '';
    final isDifferent =
        existing.toLowerCase() != incoming.toLowerCase() &&
        (existing.isNotEmpty || incoming.isNotEmpty);

    // Dimmed style for matching values, normal for differing values.
    final valueColor = isDifferent
        ? colorScheme.onSurface
        : colorScheme.onSurface.withValues(alpha: 0.5);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              existing.isEmpty ? '-' : existing,
              style: theme.textTheme.bodySmall?.copyWith(color: valueColor),
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              maxLines: 2,
            ),
          ),
          Expanded(
            child: Text(
              incoming.isEmpty ? '-' : incoming,
              style: theme.textTheme.bodySmall?.copyWith(color: valueColor),
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              maxLines: 2,
            ),
          ),
        ],
      ),
    );
  }
}

/// Action button for the entity comparison panel.
///
/// Matches the dive comparison card's button style: [FilledButton] when
/// selected (with color background and a label that reads on it),
/// [OutlinedButton] when not.
class _EntityActionButton extends StatelessWidget {
  final String label;
  final String subtitle;
  final bool isSelected;
  final Color color;
  final VoidCallback onPressed;

  const _EntityActionButton({
    required this.label,
    this.subtitle = '',
    required this.isSelected,
    required this.color,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const minSize = Size(0, 48);
    final onFill = isSelected ? foregroundOn(theme.colorScheme, color) : null;

    final child = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: onFill,
          ),
        ),
        if (subtitle.isNotEmpty)
          Text(
            subtitle,
            style: theme.textTheme.labelSmall?.copyWith(
              color:
                  onFill?.withValues(alpha: 0.85) ??
                  theme.colorScheme.onSurfaceVariant,
              fontSize: 10,
            ),
          ),
      ],
    );

    if (isSelected) {
      return FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          minimumSize: minSize,
          backgroundColor: color,
          foregroundColor: onFill,
        ),
        child: child,
      );
    }

    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: minSize,
        foregroundColor: color,
        side: BorderSide(color: color, width: 2.5),
      ),
      child: child,
    );
  }
}

class _SimpleActionBadge extends StatelessWidget {
  final DuplicateAction action;

  const _SimpleActionBadge({required this.action});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (label, color) = switch (action) {
      DuplicateAction.importAsNew => (
        context.l10n.universalImport_entityAction_importBadge,
        Colors.green.shade700,
      ),
      DuplicateAction.consolidate => (
        context.l10n.universalImport_entityAction_linkBadge,
        theme.colorScheme.primary,
      ),
      // "REPLACE", matching the dive card's badge for the same action rather
      // than introducing a second word ("Overwrite") for one enum value.
      DuplicateAction.replaceSource => (
        context.l10n.universalImport_entityAction_replaceBadge,
        Colors.blue.shade700,
      ),
      DuplicateAction.fillPlanned => (
        context.l10n.universalImport_label_fillPlanned,
        theme.colorScheme.tertiary,
      ),
      DuplicateAction.skip => (
        context.l10n.universalImport_entityAction_skipBadge,
        theme.colorScheme.error,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color, width: 1),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.bold,
          fontSize: 10,
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String label;
  final Color color;

  const _SectionLabel({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        label.toUpperCase(),
        style: theme.textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

/// Horizontal row of bulk-action buttons rendered above the duplicate list.
///
/// Visible only when at least one row is pending. The set of buttons is
/// filtered by [availableActions] so adapters that don't support certain
/// actions simply don't render the corresponding button.
class _BulkActionRow extends StatelessWidget {
  final bool isDiveTab;
  final int pendingCount;
  final int matchableConsolidateCount;
  final int replaceableCount;
  final Set<DuplicateAction> availableActions;
  final void Function(DuplicateAction) onBulkAction;

  const _BulkActionRow({
    required this.isDiveTab,
    required this.pendingCount,
    required this.matchableConsolidateCount,
    required this.replaceableCount,
    required this.availableActions,
    required this.onBulkAction,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          if (availableActions.contains(DuplicateAction.skip))
            OutlinedButton.icon(
              onPressed: () => onBulkAction(DuplicateAction.skip),
              icon: const Icon(Icons.block, size: 16),
              label: Text(
                context.l10n.universalImport_bulk_skipAll(pendingCount),
              ),
            ),
          if (availableActions.contains(DuplicateAction.importAsNew))
            OutlinedButton.icon(
              onPressed: () => onBulkAction(DuplicateAction.importAsNew),
              icon: const Icon(Icons.add_circle_outline, size: 16),
              label: Text(
                isDiveTab
                    ? context.l10n.universalImport_bulk_importAllAsNew(
                        pendingCount,
                      )
                    : context.l10n.universalImport_bulk_importAll(pendingCount),
              ),
            ),
          if (availableActions.contains(DuplicateAction.replaceSource))
            OutlinedButton.icon(
              onPressed: replaceableCount > 0
                  ? () => onBulkAction(DuplicateAction.replaceSource)
                  : null,
              icon: const Icon(Icons.sync, size: 16),
              label: Text(
                context.l10n.universalImport_bulk_replaceSourceAll(
                  replaceableCount,
                ),
              ),
            ),
          if (availableActions.contains(DuplicateAction.consolidate))
            OutlinedButton.icon(
              // Enabled only when at least one pending row is eligible for
              // consolidation (see _matchableConsolidateCount). With nothing to
              // consolidate the button stays disabled rather than firing a
              // no-op bulk action.
              onPressed: matchableConsolidateCount > 0
                  ? () => onBulkAction(DuplicateAction.consolidate)
                  : null,
              icon: const Icon(Icons.merge_type, size: 16),
              label: Text(
                context.l10n.universalImport_bulk_consolidateMatched(
                  matchableConsolidateCount,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
