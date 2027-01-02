import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/dive_import/domain/services/dive_matcher.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/import_wizard/domain/models/duplicate_action.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/import_wizard/presentation/providers/import_trip_providers.dart';
import 'package:submersion/features/import_wizard/presentation/providers/import_wizard_providers.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/computer_owner_notice.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/entity_review_list.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/import_currency_notice.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/import_source_card.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/planned_dive_picker_sheet.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/core/providers/async_value_extensions.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/import_tags_field.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/providers/tag_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The review step of the import wizard.
///
/// An [ImportSourceCard] at the top names where the import came from (issue
/// #161). Below it, always renders a [TabBar] with one tab per entity type,
/// each with a count badge. A bottom bar shows aggregate counts and an
/// "Import Selected" button that calls [onImport].
class ReviewStep extends ConsumerWidget {
  /// Fired when the user taps "Import Selected".
  final VoidCallback onImport;

  /// Fired when the user taps "Back".
  final VoidCallback? onBack;

  const ReviewStep({super.key, required this.onImport, this.onBack});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(importWizardNotifierProvider);
    final notifier = ref.read(importWizardNotifierProvider.notifier);
    final bundle = state.bundle;

    if (bundle == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final types = bundle.availableTypes;
    final counts = _AggregateCounts.compute(state);

    // Compute projected dive numbers for the review list.
    // A download sent to another profile (issue #2050) continues that
    // profile's numbering.
    final chosenDiverId = bundle.targetChoice?.chosenDiverId;
    final nextDiveNumber = ref
        .watch(
          chosenDiverId == null
              ? nextDiveNumberProvider
              : nextDiveNumberForDiverProvider(chosenDiverId),
        )
        .whenData((v) => v);
    final projectedDiveNumbers = computeProjectedDiveNumbers(
      bundle: bundle,
      nextDiveNumber: nextDiveNumber.value,
      retainSource:
          state.retainSourceDiveNumbers && bundle.hasSourceDiveNumbers,
      selections: state.selections[ImportEntityType.dives] ?? const {},
      duplicateActions:
          state.duplicateActions[ImportEntityType.dives] ?? const {},
      duplicateIndices:
          bundle.groups[ImportEntityType.dives]?.duplicateIndices ?? const {},
      nextDiveNumberByTarget: bundle.nextDiveNumberByTarget,
    );

    final existingTags = ref.watch(tagsProvider).valueOrNull ?? const <Tag>[];

    return _MultiTypeLayout(
      types: types,
      bundle: bundle,
      state: state,
      notifier: notifier,
      counts: counts,
      projectedDiveNumbers: projectedDiveNumbers,
      existingTags: existingTags,
      onImport: onImport,
      onBack: onBack,
    );
  }

  /// Compute a map from item index → projected dive number.
  ///
  /// Only assigns numbers to dives that will actually be imported as new
  /// (selected non-duplicates + duplicates with "Import as New" action).
  /// Skipped and consolidated dives are excluded.
  ///
  /// With [retainSource] on, each dive shows the number its source recorded.
  /// A dive whose source recorded none gets no projected number: what it
  /// ends up with depends on the source, so the preview does not guess
  /// (issue #1832).
  @visibleForTesting
  static Map<int, int>? computeProjectedDiveNumbers({
    required ImportBundle bundle,
    required int? nextDiveNumber,
    required bool retainSource,
    required Set<int> selections,
    required Map<int, DuplicateAction> duplicateActions,
    required Set<int> duplicateIndices,
    Map<String, int> nextDiveNumberByTarget = const {},
  }) {
    final group = bundle.groups[ImportEntityType.dives];
    if (group == null) return null;

    final items = group.items;

    // Determine which indices will be imported as new dives.
    final importIndices = <int>{};
    for (var i = 0; i < items.length; i++) {
      if (duplicateIndices.contains(i)) {
        // Duplicate: only include if action is importAsNew.
        if (duplicateActions[i] == DuplicateAction.importAsNew) {
          importIndices.add(i);
        }
      } else if (selections.contains(i)) {
        // Non-duplicate: include if selected.
        importIndices.add(i);
      }
    }

    if (retainSource) {
      return {for (final i in importIndices) i: ?items[i].diveData?.diveNumber};
    }
    if (nextDiveNumber == null && nextDiveNumberByTarget.isEmpty) return null;

    // Each profile numbers its own dives (issue #1893). A dive without a
    // target label belongs to the import's only profile when there is one,
    // otherwise to the active profile.
    int? baseFor(String? targetKey) {
      if (targetKey != null) {
        return nextDiveNumberByTarget[targetKey] ?? nextDiveNumber;
      }
      return nextDiveNumberByTarget.length == 1
          ? nextDiveNumberByTarget.values.single
          : nextDiveNumber;
    }

    // Build (index, startTime) pairs per profile for sorting.
    final byTarget = <String?, List<(int, DateTime)>>{};
    for (final i in importIndices) {
      (byTarget[items[i].target?.key] ??= []).add((
        i,
        items[i].diveData?.startTime ?? DateTime(0),
      ));
    }

    // Assign numbers oldest-first within each profile.
    final result = <int, int>{};
    for (final MapEntry(key: target, value: indexed) in byTarget.entries) {
      final base = baseFor(target);
      if (base == null) continue;
      indexed.sort((a, b) => a.$2.compareTo(b.$2));
      for (var n = 0; n < indexed.length; n++) {
        result[indexed[n].$1] = base + n;
      }
    }
    return result;
  }
}

// ---------------------------------------------------------------------------
// Multi-type layout (tab bar)
// ---------------------------------------------------------------------------

class _MultiTypeLayout extends StatefulWidget {
  final List<ImportEntityType> types;
  final ImportBundle bundle;
  final ImportWizardState state;
  final ImportWizardNotifier notifier;
  final _AggregateCounts counts;
  final Map<int, int>? projectedDiveNumbers;
  final List<Tag> existingTags;
  final VoidCallback onImport;
  final VoidCallback? onBack;

  const _MultiTypeLayout({
    required this.types,
    required this.bundle,
    required this.state,
    required this.notifier,
    required this.counts,
    this.projectedDiveNumbers,
    required this.existingTags,
    required this.onImport,
    this.onBack,
  });

  @override
  State<_MultiTypeLayout> createState() => _MultiTypeLayoutState();
}

class _MultiTypeLayoutState extends State<_MultiTypeLayout> {
  /// One per tab, so the bar's Review action can bring a tab's decision
  /// controls back into view (issue #2607).
  final Map<ImportEntityType, ScrollController> _scrollControllers = {};

  ScrollController _scrollControllerFor(ImportEntityType type) =>
      _scrollControllers.putIfAbsent(type, ScrollController.new);

  /// One per tab, to find its list below a notice that scrolls with it.
  final Map<ImportEntityType, GlobalKey> _listKeys = {};

  GlobalKey _listKeyFor(ImportEntityType type) =>
      _listKeys.putIfAbsent(type, GlobalKey.new);

  @override
  void dispose() {
    for (final controller in _scrollControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  /// Switches to the first tab with an undecided duplicate and scrolls it to
  /// the top of its list, where its bulk decision row and pending cards are listed.
  /// Switching tabs alone did nothing visible when that tab was already
  /// open, which on a single-tab download is always (issue #2607).
  void _revealPending(BuildContext tabContext) {
    final loc = widget.notifier.firstPendingLocation();
    if (loc == null) return;
    final tabIdx = widget.types.indexOf(loc.type);
    if (tabIdx < 0) return;
    final tabs = DefaultTabController.maybeOf(tabContext);
    if (tabs == null || tabs.index == tabIdx) {
      _scrollToList(loc.type);
      return;
    }
    // Another tab's list attaches only as the tab animation brings it in,
    // so scroll once the change has settled, and only if the diver has not
    // picked a different tab meanwhile.
    void onTabSettled() {
      if (tabs.indexIsChanging) return;
      tabs.removeListener(onTabSettled);
      if (tabs.index == tabIdx) _scrollToList(loc.type);
    }

    tabs.addListener(onTabSettled);
    tabs.animateTo(tabIdx);
  }

  void _scrollToList(ImportEntityType type) {
    if (!mounted) return;
    final controller = _scrollControllers[type];
    final list = _listKeys[type]?.currentContext?.findRenderObject();
    if (controller == null || !controller.hasClients || list == null) return;
    // This tab's own position: Scrollable.ensureVisible would also move the
    // tab and wizard pages around it.
    controller.position.ensureVisible(
      list,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  void _showImportOptions(BuildContext context) {
    showModalBottomSheet(
      context: context,
      // The sheet covers the review bar and its Import button, so it needs
      // a visible way out besides tapping the scrim (issue #2607).
      showDragHandle: true,
      // Two switches plus a tag field that grows with every chip added can
      // outgrow the sheet's default ~half-screen cap (issue #998 follow-up
      // added the second switch). isScrollControlled lets it grow with its
      // content instead of being squeezed into that fixed fraction; the
      // sheet's own body still scrolls internally as a second line of
      // defense once content exceeds even the full screen.
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ImportOptionsSheet(
        notifier: widget.notifier,
        existingTags: widget.existingTags,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasDives = widget.bundle.groups.containsKey(ImportEntityType.dives);
    final currencyNotice = switch (widget.bundle.priceCurrency) {
      final currency? => ImportCurrencyNotice(
        currency: currency,
        onChanged: widget.notifier.setPriceCurrency,
      ),
      null => null,
    };

    return DefaultTabController(
      length: widget.types.length,
      child: LayoutBuilder(
        builder: (context, constraints) {
          bool hasHeight(double atNormalText) =>
              constraints.maxHeight >=
              MediaQuery.textScalerOf(context).scale(atNormalText);
          final pinsNotice = hasHeight(_minHeightForPinnedNotice);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The card takes fixed height from the list below it, so a step
              // too short to spare it (a landscape phone) goes without; the
              // AppBar still names the source (issue #161).
              if (hasHeight(_minHeightForSourceCard))
                ImportSourceCard(source: widget.bundle.source),
              // Not behind the height guard: it says where the dives go.
              if (widget.bundle.targetChoice case final choice?)
                ComputerOwnerNotice(
                  choice: choice,
                  onChanged: widget.notifier.changeTargetDiver,
                  busy: widget.state.isRetargeting,
                ),
              if (pinsNotice) ?currencyNotice,
              Builder(
                builder: (context) {
                  final tabController = DefaultTabController.of(context);
                  return ListenableBuilder(
                    listenable: tabController,
                    builder: (context, _) {
                      final showOptionsButton =
                          hasDives &&
                          (widget.types.length == 1 ||
                              tabController.index ==
                                  widget.types.indexOf(ImportEntityType.dives));
                      return Row(
                        children: [
                          Expanded(
                            // Scrollable: a file import can bring seven tabs,
                            // and fixed tabs gave each a few points on a phone,
                            // too narrow to read or to see which tab held the
                            // duplicates keeping Import disabled (#3110).
                            child: TabBar(
                              isScrollable: true,
                              tabAlignment: TabAlignment.start,
                              labelPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              indicatorWeight: 3,
                              indicatorSize: TabBarIndicatorSize.label,
                              indicatorColor: colorScheme.primary,
                              labelColor: colorScheme.primary,
                              unselectedLabelColor:
                                  colorScheme.onSurfaceVariant,
                              labelStyle: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                              unselectedLabelStyle: theme.textTheme.titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w500),
                              tabs: [
                                for (final type in widget.types)
                                  Tab(
                                    height: 36,
                                    child: _TabLabel(
                                      label: _tabLabel(
                                        type,
                                        widget
                                            .bundle
                                            .groups[type]!
                                            .items
                                            .length,
                                      ),
                                      pendingCount: widget.state
                                          .pendingFor(type)
                                          .length,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (showOptionsButton)
                            TextButton.icon(
                              icon: const Icon(Icons.tune, size: 18),
                              label: Text(
                                context.l10n.universalImport_label_options,
                              ),
                              onPressed: () => _showImportOptions(context),
                            ),
                        ],
                      );
                    },
                  );
                },
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    for (final type in widget.types)
                      _EntityTab(
                        type: type,
                        header: pinsNotice ? null : currencyNotice,
                        scrollController: _scrollControllerFor(type),
                        listKey: _listKeyFor(type),
                        bundle: widget.bundle,
                        state: widget.state,
                        notifier: widget.notifier,
                        projectedDiveNumbers: type == ImportEntityType.dives
                            ? widget.projectedDiveNumbers
                            : null,
                      ),
                  ],
                ),
              ),
              Builder(
                builder: (ctx) => _BottomBar(
                  counts: widget.counts,
                  onImport: widget.onImport,
                  onBack: widget.onBack,
                  hasPendingReviews: widget.state.hasPendingReviews,
                  totalPending: widget.state.totalPending,
                  busy: widget.state.isRetargeting,
                  finishesWithNothing:
                      widget.bundle.source.savesDownloadPosition,
                  onReviewPending: () => _revealPending(ctx),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// The Review step height, at 1x text, below which the source card is
  /// left out. The tab row, bottom bar and card together take about 200 at
  /// 1x; this keeps room for at least a row of the list beside them.
  static const _minHeightForSourceCard = 320.0;

  /// The Review step height, at 1x text, below which the currency notice
  /// scrolls with the list instead of standing above the tabs. The tab row
  /// and a bottom bar with undecided duplicates leave a landscape phone no
  /// room for it (issue #6235); with the card and the notice as well, this
  /// keeps some of the list in view.
  static const _minHeightForPinnedNotice = 400.0;

  String _tabLabel(ImportEntityType type, int count) {
    return '${_typeDisplayName(type)} ($count)';
  }

  String _typeDisplayName(ImportEntityType type) {
    final l10n = context.l10n;
    switch (type) {
      case ImportEntityType.dives:
        return l10n.diveImport_uddf_dives;
      case ImportEntityType.sites:
        return l10n.diveImport_uddf_sites;
      case ImportEntityType.buddies:
        return l10n.diveImport_uddf_buddies;
      case ImportEntityType.equipment:
        return l10n.diveImport_uddf_equipment;
      case ImportEntityType.trips:
        return l10n.diveImport_uddf_trips;
      case ImportEntityType.certifications:
        return l10n.diveImport_uddf_certifications;
      case ImportEntityType.diveCenters:
        return l10n.diveImport_uddf_diveCenters;
      case ImportEntityType.tags:
        return l10n.diveImport_uddf_tags;
      case ImportEntityType.diveTypes:
        return l10n.diveImport_uddf_diveTypes;
      case ImportEntityType.equipmentSets:
        return l10n.diveImport_uddf_equipmentSets;
      case ImportEntityType.courses:
        return l10n.diveImport_uddf_tabCourses;
      case ImportEntityType.media:
        return l10n.diveImport_uddf_media;
      case ImportEntityType.fills:
        return l10n.diveImport_uddf_fills;
    }
  }
}

/// A review tab's label, marked with how many of its duplicates still need a
/// decision. Any one of them disables Import, and a diver who has decided
/// every dive otherwise had no way to tell which other tab was holding it
/// (#3110).
class _TabLabel extends StatelessWidget {
  final String label;
  final int pendingCount;

  const _TabLabel({required this.label, required this.pendingCount});

  @override
  Widget build(BuildContext context) {
    if (pendingCount == 0) return Text(label);
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label),
        const SizedBox(width: 6),
        Semantics(
          label: context.l10n.universalImport_pending_gateHint(pendingCount),
          excludeSemantics: true,
          child: Badge.count(
            count: pendingCount,
            backgroundColor: colorScheme.tertiary,
            textColor: colorScheme.onTertiary,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Single tab content (used by multi-type layout)
// ---------------------------------------------------------------------------

class _EntityTab extends ConsumerWidget {
  final ImportEntityType type;
  final ScrollController scrollController;

  /// On the list itself, below [header].
  final GlobalKey listKey;
  final ImportBundle bundle;
  final ImportWizardState state;
  final ImportWizardNotifier notifier;
  final Map<int, int>? projectedDiveNumbers;

  /// Shown above the list and scrolled with it.
  final Widget? header;

  const _EntityTab({
    required this.type,
    this.header,
    required this.scrollController,
    required this.listKey,
    required this.bundle,
    required this.state,
    required this.notifier,
    this.projectedDiveNumbers,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = bundle.groups[type]!;
    final selectedIndices = state.selections[type] ?? const <int>{};
    final duplicateActions = state.duplicateActions[type] ?? const {};
    // Per-tab, not per-adapter: an adapter may implement an action for only
    // some entity types (e.g. Universal supports replaceSource on sites only).
    final availableActions = notifier.duplicateActionsFor(type);

    // Planned dives a download may fill (issue #2002). Only the dives tab of
    // an adapter that offers the action needs them; other tabs never read
    // the provider.
    final offersFill =
        type == ImportEntityType.dives &&
        availableActions.contains(DuplicateAction.fillPlanned);
    final plannedDives = offersFill
        ? ref
                  .watch(
                    fillCandidatesProvider(
                      bundle.targetChoice?.chosenDiverId ?? notifier.diverId,
                    ),
                  )
                  .value ??
              const <Dive>[]
        : const <Dive>[];
    final units = ref.watch(unitFormatterProvider);
    // The trip each new dive will be saved in (issue #3022).
    final tripNames = type == ImportEntityType.dives
        ? ref.watch(importReviewTripNamesProvider)
        : const <int, String>{};
    String? plannedLabelFor(int index) {
      final plannedId = group.matchResults?[index]?.fillTarget?.diveId;
      if (plannedId == null) return null;
      final dive = plannedDives.where((d) => d.id == plannedId).firstOrNull;
      if (dive == null) return null;
      final label = plannedDiveLabel(dive, units, context.l10n);
      return dive.profile.isNotEmpty
          ? '$label. ${context.l10n.universalImport_fillPlanned_replacesProfile}'
          : label;
    }

    Future<void> changeFillTarget(int index) async {
      final current = group.matchResults?[index]?.fillTarget?.diveId;
      // A plan takes one download: the ones other rows of this batch
      // already fill are not on offer, or the second fill would find its
      // target promoted and silently import as new instead.
      final taken = <String>{
        for (final entry in (group.matchResults ?? const {}).entries)
          if (entry.key != index) ?entry.value.fillTarget?.diveId,
      };
      final picked = await showPlannedDivePicker(
        context,
        plannedDives: plannedDives,
        selectedId: current,
        unavailableIds: taken,
        // A download that fits more than one draft (issue #637) lists those
        // drafts first.
        leadingIds:
            group.matchResults?[index]?.fillCandidates ?? const <String>[],
      );
      if (picked == null) return;
      final target = plannedDives.where((d) => d.id == picked).firstOrNull;
      notifier.setFillTarget(
        index,
        target == null ? null : FillTarget.of(target),
      );
    }

    final list = EntityReviewList(
      key: listKey,
      group: group,
      selectedIndices: selectedIndices,
      duplicateActions: duplicateActions,
      availableActions: availableActions,
      pendingIndices: state.pendingFor(type),
      onToggleSelection: (i) => notifier.toggleSelection(type, i),
      onSetSelections: (indices, select) =>
          notifier.setSelections(type, indices, select),
      onDuplicateActionChanged: (i, a) {
        notifier.setDuplicateAction(type, i, a);
        _showActionSnackbar(
          context,
          context.l10n.universalImport_snackbar_markedAs(
            _actionLabel(context, a),
          ),
        );
      },
      onBulkAction: (action) {
        final count = state.pendingFor(type).length;
        notifier.applyBulkAction(type, action);
        _showActionSnackbar(
          context,
          context.l10n.universalImport_snackbar_bulkMarkedAs(
            count,
            _actionLabel(context, action),
          ),
        );
      },
      onSelectAll: () => notifier.selectAll(type),
      onDeselectAll: () => notifier.deselectAll(type),
      existingDiveIdForIndex: (i) => group.matchResults?[i]?.diveId ?? '',
      projectedDiveNumbers: projectedDiveNumbers,
      sortField: type == ImportEntityType.dives ? state.diveSortField : null,
      sortAscending: state.diveSortAscending,
      onSortFieldChanged: type == ImportEntityType.dives
          ? notifier.setDiveSortField
          : null,
      plannedDiveLabelForIndex: offersFill ? plannedLabelFor : null,
      onChangeFillTarget: offersFill ? changeFillTarget : null,
      tripNameForIndex: type == ImportEntityType.dives
          ? (i) => tripNames[i]
          : null,
    );
    return SingleChildScrollView(
      controller: scrollController,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [?header, list],
      ),
    );
  }
}

String _actionLabel(
  BuildContext context,
  DuplicateAction action,
) => switch (action) {
  DuplicateAction.skip => context.l10n.universalImport_label_skip,
  DuplicateAction.importAsNew => context.l10n.universalImport_label_importAsNew,
  DuplicateAction.consolidate => context.l10n.universalImport_label_consolidate,
  DuplicateAction.replaceSource =>
    context.l10n.universalImport_label_replaceSource,
  DuplicateAction.fillPlanned => context.l10n.universalImport_label_fillPlanned,
};

void _showActionSnackbar(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(milliseconds: 1500),
        behavior: SnackBarBehavior.floating,
      ),
    );
}

// ---------------------------------------------------------------------------
// Bottom bar
// ---------------------------------------------------------------------------

class _BottomBar extends StatelessWidget {
  final _AggregateCounts counts;
  final VoidCallback onImport;
  final VoidCallback? onBack;
  final bool hasPendingReviews;
  final int totalPending;
  final VoidCallback onReviewPending;

  /// The rows are being re-checked (issue #2050): importing now would apply
  /// the previous profile's choices, so the button waits.
  final bool busy;

  /// Whether the button still runs the import, as Done, when nothing is
  /// written. A dive computer or Garmin watch download records where the
  /// next download starts; with every item skipped (already logged, or
  /// before the date cutoff) a disabled button meant that never happened,
  /// and every later download fetched the whole logbook again (issue
  /// #5820).
  final bool finishesWithNothing;

  const _BottomBar({
    required this.counts,
    required this.onImport,
    this.onBack,
    required this.hasPendingReviews,
    required this.totalPending,
    required this.onReviewPending,
    this.busy = false,
    this.finishesWithNothing = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final parts = <String>[];
    if (counts.importing > 0) {
      parts.add(l10n.universalImport_counts_new(counts.importing));
    }
    if (counts.consolidating > 0) {
      parts.add(l10n.universalImport_counts_merging(counts.consolidating));
    }
    if (counts.replacing > 0) {
      parts.add(l10n.universalImport_counts_replacing(counts.replacing));
    }
    if (counts.filling > 0) {
      parts.add(l10n.universalImport_counts_filling(counts.filling));
    }
    if (counts.skipping > 0) {
      parts.add(l10n.universalImport_counts_skipped(counts.skipping));
    }

    // While duplicates await a decision the hint above already says so;
    // "Nothing selected" would point the diver at the wrong control.
    final countsText = parts.isNotEmpty
        ? parts.join(', ')
        : hasPendingReviews
        ? ''
        : l10n.universalImport_counts_nothingSelected;

    // Nothing to write and nothing left to decide: a download finishes as
    // Done so the computer still records where the next one stops.
    final finishOnly =
        counts.writing == 0 && finishesWithNothing && !hasPendingReviews;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasPendingReviews) ...[
              Semantics(
                liveRegion: true,
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: theme.colorScheme.tertiary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        context.l10n.universalImport_pending_gateHint(
                          totalPending,
                        ),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.tertiary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: onReviewPending,
                      child: Text(
                        context.l10n.universalImport_pending_reviewAction,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                if (onBack != null)
                  TextButton(
                    onPressed: onBack,
                    child: Text(l10n.common_action_back),
                  ),
                Expanded(
                  child: Text(
                    countsText,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                FilledButton(
                  onPressed:
                      (busy ||
                          hasPendingReviews ||
                          (counts.writing == 0 && !finishOnly))
                      ? null
                      : onImport,
                  child: Text(
                    finishOnly
                        ? l10n.universalImport_action_done
                        : l10n.universalImport_action_importSelected,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Aggregate counts
// ---------------------------------------------------------------------------

/// Computed aggregate counts for the bottom bar summary text.
class _AggregateCounts {
  final int importing;
  final int consolidating;
  final int skipping;
  final int replacing;

  /// Duplicates with [DuplicateAction.fillPlanned] (issue #2002).
  final int filling;

  const _AggregateCounts({
    required this.importing,
    required this.consolidating,
    required this.skipping,
    required this.replacing,
    this.filling = 0,
  });

  /// Rows the import will write: everything but skips. A download whose
  /// every dive fills a planned dive must still be importable (issue #2607).
  int get writing => importing + consolidating + replacing + filling;

  /// Compute counts from [ImportWizardState].
  ///
  /// - importing: selected non-duplicate items + duplicates with
  ///   [DuplicateAction.importAsNew]
  /// - consolidating: duplicates with [DuplicateAction.consolidate]
  /// - skipping: duplicates with [DuplicateAction.skip] + non-selected
  ///   non-duplicate items
  /// - replacing: duplicates with [DuplicateAction.replaceSource]
  /// - filling: duplicates with [DuplicateAction.fillPlanned]
  ///
  /// A duplicate still pending review counts toward none of these: it is
  /// not yet decided, and calling it skipped beside the "needs a decision"
  /// hint contradicted the hint (issue #2607).
  static _AggregateCounts compute(ImportWizardState state) {
    final bundle = state.bundle;
    if (bundle == null) {
      return const _AggregateCounts(
        importing: 0,
        consolidating: 0,
        skipping: 0,
        replacing: 0,
      );
    }

    var importing = 0;
    var consolidating = 0;
    var skipping = 0;
    var replacing = 0;
    var filling = 0;

    for (final entry in bundle.groups.entries) {
      final type = entry.key;
      final group = entry.value;
      final selectedIndices = state.selections[type] ?? const <int>{};
      final duplicateActions =
          state.duplicateActions[type] ?? const <int, DuplicateAction>{};
      final pending = state.pendingFor(type);

      // Non-duplicate items
      for (int i = 0; i < group.items.length; i++) {
        if (!group.duplicateIndices.contains(i)) {
          if (selectedIndices.contains(i)) {
            importing++;
          } else {
            skipping++;
          }
        }
      }

      // Duplicate items
      for (final dupIndex in group.duplicateIndices) {
        if (pending.contains(dupIndex)) continue;
        final action =
            duplicateActions[dupIndex] ?? _defaultAction(group, dupIndex);
        switch (action) {
          case DuplicateAction.importAsNew:
            importing++;
          case DuplicateAction.consolidate:
            consolidating++;
          case DuplicateAction.skip:
            skipping++;
          case DuplicateAction.replaceSource:
            replacing++;
          case DuplicateAction.fillPlanned:
            filling++;
        }
      }
    }

    return _AggregateCounts(
      importing: importing,
      consolidating: consolidating,
      skipping: skipping,
      replacing: replacing,
      filling: filling,
    );
  }

  static DuplicateAction _defaultAction(EntityGroup group, int index) {
    final result = group.matchResults?[index];
    if (result == null) return DuplicateAction.skip;
    return result.isProbable
        ? DuplicateAction.skip
        : DuplicateAction.importAsNew;
  }
}

/// Bottom sheet content for import options (retain dive numbers + tags).
///
/// Uses [StateNotifier.addListener] to reactively rebuild when the notifier's
/// state changes, avoiding the need for a [ProviderScope] in the overlay tree.
class _ImportOptionsSheet extends StatefulWidget {
  final ImportWizardNotifier notifier;
  final List<Tag> existingTags;

  const _ImportOptionsSheet({
    required this.notifier,
    required this.existingTags,
  });

  @override
  State<_ImportOptionsSheet> createState() => _ImportOptionsSheetState();
}

class _ImportOptionsSheetState extends State<_ImportOptionsSheet> {
  ImportWizardState? _currentState;
  late final Function() _removeListener;

  @override
  void initState() {
    super.initState();
    _removeListener = widget.notifier.addListener((state) {
      if (mounted) {
        setState(() => _currentState = state);
      } else {
        _currentState = state;
      }
    });
  }

  @override
  void dispose() {
    _removeListener();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = _currentState;
    if (state == null) return const SizedBox.shrink();
    final hasSourceNumbers = state.bundle?.hasSourceDiveNumbers ?? false;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            // Second line of defense: isScrollControlled at the call site
            // already lets the sheet grow with its content, but a small screen
            // (or a tag field with several chips) can still exceed even that,
            // so the body scrolls internally rather than overflowing (issue
            // #998 follow-up).
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.universalImport_title_importOptions,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                // Disabled, and saying why, when no dive in this source carries a
                // number: an enabled switch that changes nothing is what issue
                // #1832 reported.
                SwitchListTile(
                  title: Text(
                    context.l10n.universalImport_label_retainDiveNumbers,
                  ),
                  subtitle: Text(
                    hasSourceNumbers
                        ? context
                              .l10n
                              .universalImport_label_retainDiveNumbersSubtitle
                        : context
                              .l10n
                              .universalImport_label_retainDiveNumbersUnavailable,
                  ),
                  value: hasSourceNumbers && state.retainSourceDiveNumbers,
                  onChanged: hasSourceNumbers
                      ? (value) =>
                            widget.notifier.setRetainSourceDiveNumbers(value)
                      : null,
                ),
                if (widget.notifier.treatsComputerAsBackup case final asBackup?)
                  SwitchListTile(
                    key: const ValueKey('import_treat_as_backup'),
                    title: Text(
                      context.l10n.universalImport_label_leaveOutCylinders,
                    ),
                    subtitle: Text(
                      context
                          .l10n
                          .universalImport_label_leaveOutCylindersSubtitle,
                    ),
                    value: asBackup,
                    onChanged: widget.notifier.setTreatComputerAsBackup,
                  ),
                // Session-only override of the diver's saved auto-tag preference
                // (issue #998 follow-up). Starts from that preference -- whatever
                // initializeDefaultTag already seeded importTags with -- but
                // toggling it here never writes back to the setting; it only adds
                // or removes this one import's default tag.
                SwitchListTile(
                  title: Text(
                    context.l10n.universalImport_label_autoTagThisImport,
                  ),
                  subtitle: Text(
                    context
                        .l10n
                        .universalImport_label_autoTagThisImportSubtitle,
                  ),
                  value: widget.notifier.isAutoTagForThisImportEnabled,
                  onChanged: (value) =>
                      widget.notifier.setAutoTagForThisImport(value),
                ),
                const Divider(),
                ImportTagsField(
                  tags: state.importTags,
                  existingTags: widget.existingTags,
                  onAdd: (tag) => widget.notifier.addImportTag(tag),
                  onRemove: (index) => widget.notifier.removeImportTag(index),
                ),
              ],
            ),
          ),
        ),
        // The sheet hides the Import button beneath it; without this the
        // only way back was tapping the scrim (issue #2607). Kept outside the
        // scroll view so a long tag list cannot push it below the fold.
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.l10n.common_action_done),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
