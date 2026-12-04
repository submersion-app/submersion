import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/features/dive_centers/presentation/pages/dive_center_edit_routes.dart';
import 'package:submersion/features/query/presentation/widgets/query_chips_frame.dart';
import 'package:submersion/core/constants/sort_options_display.dart';
import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/estimated_row_scroll.dart';
import 'package:submersion/shared/widgets/master_detail/keyboard_list_navigator.dart';
import 'package:submersion/shared/selection/bulk_action.dart';
import 'package:submersion/shared/selection/select_items_menu_entries.dart';
import 'package:submersion/shared/selection/selectable_list_scope.dart';
import 'package:submersion/shared/selection/selection_leading.dart';
import 'package:submersion/shared/selection/selection_app_bar.dart';
import 'package:submersion/shared/selection/selection_controller.dart';
import 'package:submersion/shared/selection/selection_state.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/shared/widgets/entity_table/entity_table_view.dart';
import 'package:submersion/shared/widgets/list_view_mode_toggle.dart';
import 'package:submersion/shared/widgets/master_detail/list_position_restorer.dart';
import 'package:submersion/shared/widgets/master_detail/map_view_toggle_button.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_form_scope.dart';
import 'package:submersion/shared/widgets/master_detail/remembered_selection.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/shared/widgets/sort_bottom_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_centers/presentation/price_labels.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_price_providers.dart';
import 'package:submersion/features/dive_centers/domain/constants/dive_center_field.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/compact_dive_center_list_tile.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dense_dive_center_list_tile.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_delete_usage.dart';
import 'package:submersion/shared/widgets/feature_accent.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_query_providers.dart';
import 'package:submersion/features/dive_centers/query/dive_center_query_entity.dart';
import 'package:submersion/features/query/presentation/widgets/entity_search_action.dart';
import 'package:submersion/features/query/presentation/widgets/entity_search_frame.dart';
import 'package:submersion/features/query/presentation/providers/query_id_set_providers.dart';
import 'package:submersion/features/query/presentation/widgets/query_filter_sheet.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_list_count_provider.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_closed_tag.dart';
import 'package:submersion/features/settings/presentation/providers/list_arrangement_writes.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_avatar.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

/// Content widget for the dive center list, used in master-detail layout.
class DiveCenterListContent extends ConsumerStatefulWidget {
  final void Function(String?)? onItemSelected;
  final String? selectedId;
  final bool showAppBar;
  final Widget? floatingActionButton;

  /// Callback for when an item is tapped in map mode.
  /// When provided along with [isMapMode], this will be called instead of
  /// navigating to the detail page.
  final void Function(DiveCenter center)? onItemTapForMap;

  /// Whether the list is being displayed alongside a map.
  /// When true and [onItemTapForMap] is provided, tapping an item will call
  /// [onItemTapForMap] instead of navigating to the detail page.
  final bool isMapMode;

  /// Whether map view is currently active (for toggle button highlight).
  final bool isMapViewActive;

  /// Callback when map view toggle is pressed.
  /// If null, the map icon will navigate to the map page (mobile behavior).
  final VoidCallback? onMapViewToggle;

  /// Drives bulk selection from outside the list when set.
  ///
  /// In table mode the page's header carries the overflow menu, "Select
  /// items" among it, so the page has to reach the same controller the rows
  /// use. Left null, the list owns its own.
  final SelectionController? selectionController;

  const DiveCenterListContent({
    super.key,
    this.onItemSelected,
    this.selectedId,
    this.showAppBar = true,
    this.floatingActionButton,
    this.onItemTapForMap,
    this.isMapMode = false,
    this.isMapViewActive = false,
    this.onMapViewToggle,
    this.selectionController,
  });

  @override
  ConsumerState<DiveCenterListContent> createState() =>
      _DiveCenterListContentState();
}

class _DiveCenterListContentState extends ConsumerState<DiveCenterListContent> {
  /// The bulk-selection state machine for this list: the page's when it
  /// passes one, otherwise this list's own.
  late final SelectionController _selection = _adoptSelection();

  /// Only a controller this list created is this list's to dispose. Set in
  /// the same step that picks the controller, so the two cannot disagree.
  bool _ownsSelection = false;

  SelectionController _adoptSelection() {
    final external = widget.selectionController;
    _ownsSelection = external == null;
    return external ?? SelectionController();
  }

  /// Convenience mirrors of the controller, so the widget tree reads clearly.
  bool get _isSelectionMode => _selection.value.isActive;
  Set<String> get _selectedIds => _selection.value.checkedIds;

  final ScrollController _scrollController = ScrollController();
  String? _lastScrolledToId;
  bool _selectionFromList = false;

  /// Brings the list back to the dive center last opened when it is built again
  /// after the diver left it (#3301).
  late final ListPositionRestorer _positionRestorer = ListPositionRestorer(
    controller: _scrollController,
    attempt: _restoreRememberedDiveCenter,
  );

  @override
  void initState() {
    super.initState();
    _positionRestorer.start(ref, sortedDiveCentersProvider);
  }

  @override
  void dispose() {
    _positionRestorer.dispose();
    _scrollController.dispose();
    if (_ownsSelection) _selection.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(DiveCenterListContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedId != null &&
        widget.selectedId != oldWidget.selectedId &&
        widget.selectedId != _lastScrolledToId) {
      if (_selectionFromList) {
        _selectionFromList = false;
        _lastScrolledToId = widget.selectedId;
      } else {
        _scrollToSelectedItem();
      }
    }
  }

  /// One try at showing the selected dive center (one in the address) or,
  /// failing that, the dive center last opened, for [_positionRestorer]: true
  /// once there is nothing left to wait for. A list pushed over another page
  /// starts at its top unless its address names one.
  bool _restoreRememberedDiveCenter() {
    if (!mounted) return true;
    return restoreListPosition(
      context,
      items: ref.read(sortedDiveCentersProvider),
      selectedId: widget.selectedId,
      rememberedId: ref.read(highlightedDiveCenterIdProvider),
      idOf: (item) => item.id,
      controller: _scrollController,
      scrollTo: (id) => _scrollToSelectedItem(targetId: id, jump: true),
    );
  }

  /// Scrolls to [targetId], or the selected dive center when omitted. [jump]
  /// moves straight there, for a list being restored, which should not visibly
  /// travel from the top.
  void _scrollToSelectedItem({String? targetId, bool jump = false}) {
    final target = targetId ?? widget.selectedId;
    if (target == null || !_scrollController.hasClients) return;
    final items = ref.read(sortedDiveCentersProvider).value;
    if (items == null) return;
    final index = items.indexWhere((item) => item.id == target);
    if (index < 0) return;
    _lastScrolledToId = target;
    scrollToEstimatedRow(
      _scrollController,
      index: index,
      rowCount: items.length,
      jump: jump,
    );
  }

  void _handleItemTap(DiveCenter center) {
    // In map mode, call onItemTapForMap instead of navigating
    if (widget.isMapMode && widget.onItemTapForMap != null) {
      // Also update the visual selection highlight
      if (widget.onItemSelected != null) {
        _selectionFromList = true;
        widget.onItemSelected!(center.id);
      }
      widget.onItemTapForMap!(center);
      return;
    }

    ref.read(highlightedDiveCenterIdProvider.notifier).state = center.id;
    forgetClosedPane(ref, RecordListSection.diveCenters);

    if (widget.onItemSelected != null) {
      _selectionFromList = true;
      widget.onItemSelected!(center.id);
    } else {
      context.push('/dive-centers/${center.id}');
    }
  }

  void _setQuery(QueryNode? query) =>
      ref.read(diveCenterQueryProvider.notifier).state = query;

  /// The list body with the query's chips above it (#2365).
  Widget _withQueryChips(Widget child) => EntitySearchFrame(
    subject: QuerySubject.centers,
    root: diveCenterQueryEntity,
    query: ref.watch(diveCenterQueryProvider),
    onChanged: _setQuery,
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final viewMode = ref.watch(diveCenterListViewModeProvider);

    // Table mode uses a dedicated scaffold with column configuration support.
    if (viewMode == ListViewMode.table) {
      return _buildTableModeScaffold(
        context,
        ref.watch(filteredDiveCentersProvider),
      );
    }

    final centersAsync = ref.watch(sortedDiveCentersProvider);
    final visibleCenters = centersAsync.value ?? const <DiveCenter>[];
    final visibleIds = visibleCenters.map((c) => c.id).toList();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _selection.pruneToSettled(
          centersAsync,
          (rows) => rows.map((c) => c.id),
        );
      }
    });

    // Built inside the selection listener below so rows re-render as checks
    // change; computing it here would leave the list frozen mid-selection.
    Widget buildContent() {
      return _withQueryChips(
        centersAsync.when(
          data: (centers) => centers.isEmpty
              ? _buildEmptyState(context)
              : _buildCenterList(context, ref, centers),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stack) => _buildErrorState(context, error),
        ),
      );
    }

    if (!widget.showAppBar) {
      return SelectableListScope(
        controller: _selection,
        selectableIds: visibleIds,
        child: ValueListenableBuilder<SelectionState>(
          valueListenable: _selection,
          builder: (context, selection, _) => Column(
            children: [
              selection.isActive
                  ? _buildSelectionBar(visibleCenters, SelectionBarShell.pane)
                  : _buildCompactAppBar(context),
              Expanded(child: buildContent()),
            ],
          ),
        ),
      );
    }

    return SelectableListScope(
      controller: _selection,
      selectableIds: visibleIds,
      child: ValueListenableBuilder<SelectionState>(
        valueListenable: _selection,
        builder: (context, selection, _) => Scaffold(
          appBar: selection.isActive
              ? _buildSelectionBar(visibleCenters, SelectionBarShell.appBar)
              : AppBar(
                  title: FeatureAppBarTitle(
                    featureId: 'dive-centers',
                    title: context.l10n.diveCenters_title,
                    subtitle: diveCenterListCountLabel(context, ref),
                  ),
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.map),
                      tooltip: context.l10n.diveCenters_tooltip_mapView,
                      onPressed: () => context.push('/dive-centers/map'),
                    ),
                    EntitySearchAction(
                      subject: QuerySubject.centers,
                      active: ref.watch(diveCenterQueryProvider) != null,
                      tooltip: context.l10n.diveCenters_tooltip_search,
                    ),
                    IconButton(
                      icon: const Icon(Icons.sort),
                      tooltip: context.l10n.diveCenters_tooltip_sort,
                      onPressed: () => _showSortSheet(context),
                    ),
                    QueryFilterAction(
                      provider: diveCenterQueryProvider,
                      subject: QuerySubject.centers,
                      root: diveCenterQueryEntity,
                    ),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert),
                      tooltip: context.l10n.diveCenters_tooltip_moreOptions,
                      onSelected: (value) {
                        if (value == 'import') {
                          context.push('/dive-centers/import');
                        } else if (value.startsWith('view_')) {
                          final mode = ListViewMode.fromName(
                            value.replaceFirst('view_', ''),
                          );
                          ref
                              .read(settingsProvider.notifier)
                              .setDiveCenterListViewMode(mode);
                        }
                      },
                      itemBuilder: (context) {
                        final currentMode = ref.read(
                          diveCenterListViewModeProvider,
                        );
                        return [
                          ...selectItemsMenuEntries(
                            context,
                            onSelect: _selection.enterExplicit,
                          ),
                          ...ListViewModeToggle.menuItems(
                            context,
                            currentMode: currentMode,
                            modes: const [
                              ListViewMode.detailed,
                              ListViewMode.compact,
                              ListViewMode.table,
                            ],
                          ),
                          const PopupMenuDivider(),
                          PopupMenuItem(
                            value: 'import',
                            child: ListTile(
                              leading: const Icon(Icons.download),
                              title: Text(
                                context.l10n.diveCenters_action_import,
                              ),
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                        ];
                      },
                    ),
                  ],
                ),
          body: buildContent(),
          floatingActionButton: selection.isActive
              ? null
              : widget.floatingActionButton,
        ),
      ),
    );
  }

  /// Build the layout for table mode content.
  ///
  /// When used inside [TableModeLayout] (showAppBar: false), this provides
  /// only the compact app bar (sort controls, etc.) and the table.
  /// The outer Scaffold, map, and column settings are all managed by
  /// [TableModeLayout].
  /// Dive centers offer no extras beyond the baseline.
  ///
  /// Merge exists for dives, sites, buddies, divers and tags, but nowhere
  /// under dive_centers -- there is no single-center merge to lift, so one is
  /// not invented here.
  SelectionAppBar _buildSelectionBar(
    List<DiveCenter> centers,
    SelectionBarShell shell,
  ) {
    return SelectionAppBar(
      controller: _selection,
      selectableIds: centers.map((c) => c.id).toList(),
      actions: const [],
      shell: shell,
      onDelete: _confirmAndDelete,
    );
  }

  /// One tap policy for every dive-center row.
  ///
  /// The selection checks come first: [_handleItemTap] short-circuits to the
  /// map callback when isMapMode, so deferring to it would open a centre
  /// instead of toggling it while selecting on the map page.
  void _handleRowTap(DiveCenter center) {
    if (SelectableListScope.isModifierPressed()) {
      _selection.enterImplicit(center.id);
      return;
    }
    if (_isSelectionMode) {
      _selection.toggle(center.id);
      return;
    }
    _handleItemTap(center);
  }

  Future<BulkActionOutcome> _confirmAndDelete() async {
    final ids = _selectedIds.toList();
    if (ids.isEmpty) return BulkActionOutcome.cancelled;

    final usage = await readDiveCenterDeleteUsage(ref, ids);
    if (!mounted) return BulkActionOutcome.cancelled;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.common_bulkDelete_title(ids.length)),
        content: Text(
          withDiveCenterDeleteUsage(
            ctx.l10n,
            ctx.l10n.common_bulkDelete_body,
            usage,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: Text(ctx.l10n.common_action_delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return BulkActionOutcome.cancelled;

    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(diveCenterListNotifierProvider.notifier);
    _selection.exit();
    for (final id in ids) {
      await notifier.deleteDiveCenter(id);
    }
    if (!mounted) return BulkActionOutcome.completed;
    messenger.showSnackBar(
      SnackBar(
        content: Text(context.l10n.common_bulkDelete_snackbar(ids.length)),
      ),
    );
    return BulkActionOutcome.completed;
  }

  Widget _buildTableModeScaffold(
    BuildContext context,
    AsyncValue<List<DiveCenter>> centersAsync,
  ) {
    final visibleIds = (centersAsync.value ?? const <DiveCenter>[])
        .map((c) => c.id)
        .toList();

    // Same pruning the list path does: drop checked centers that fell out of
    // the visible list, so the count matches what is on screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _selection.pruneToSettled(
          centersAsync,
          (rows) => rows.map((c) => c.id),
        );
      }
    });

    // The scope carries Escape, Ctrl/Cmd-A and the Android back handling, and
    // the builder is what repaints the table as checks change -- the table is
    // built inside it for that reason.
    return SelectableListScope(
      controller: _selection,
      selectableIds: visibleIds,
      child: ValueListenableBuilder<SelectionState>(
        valueListenable: _selection,
        builder: (context, selection, _) {
          final centers = centersAsync.value ?? const <DiveCenter>[];
          // Table mode has no app bar of its own: "Select items" sits in the
          // page header's overflow menu, and the contextual bar opens above
          // the table while selecting.
          return Column(
            children: [
              if (selection.isActive)
                _buildSelectionBar(centers, SelectionBarShell.pane),
              Expanded(
                child: _withQueryChips(_buildTableView(context, centersAsync)),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Build the [EntityTableView] for dive center table mode.
  ///
  /// Every row's dive count comes from the one [diveCenterDiveCountsProvider]
  /// read, the same source the list tiles use. The spinner stays until that
  /// read first settles, so a table sorted by count never paints zeros and
  /// then reorders; after that a refresh keeps the last counts on screen.
  Widget _buildTableView(
    BuildContext context,
    AsyncValue<List<DiveCenter>> centersAsync,
  ) {
    return centersAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, s) => _buildErrorState(context, e),
      data: (centers) {
        if (centers.isEmpty) {
          return _buildEmptyState(context);
        }
        final countsAsync = ref.watch(diveCenterDiveCountsProvider);
        if (!countsAsync.hasSettled) {
          return const Center(child: CircularProgressIndicator());
        }
        final config = ref.watch(diveCenterTableConfigProvider);
        final notifier = ref.read(diveCenterTableConfigProvider.notifier);
        final units = ref.watch(unitFormatterProvider);

        final diveCounts = countsAsync.value ?? const <String, int>{};
        final rows = [
          for (final center in centers)
            (center: center, diveCount: diveCounts[center.id] ?? 0),
        ];

        return EntityTableView<DiveCenterRow, DiveCenterField>(
          entities: rows,
          idExtractor: (d) => d.center.id,
          adapter: DiveCenterFieldAdapter.instance,
          config: config,
          units: units,
          onSortFieldChanged: notifier.setSortField,
          onResizeColumn: notifier.resizeColumn,
          onHideColumn: notifier.hideColumn,
          onEntityTapDown: (id) {
            ref.read(highlightedDiveCenterIdProvider.notifier).state = id;
            // The same row again sets no new highlight; the pane is reopened all
            // the same, so it is no longer one the diver emptied (#3301).
            forgetClosedPane(ref, RecordListSection.diveCenters);
          },
          onEntityTap: (id) {
            if (_isSelectionMode) _selection.toggle(id);
          },
          selectedIds: _selectedIds,
          isSelectionMode: _isSelectionMode,
          onEntityDoubleTap: (id) {
            context.push('/dive-centers/$id');
          },
          highlightedId: ref.watch(highlightedDiveCenterIdProvider),
          // A permanently closed center: greyed, tagged by name (#3379).
          isEntityMuted: (row) => row.center.isPermanentlyClosed,
          cellTrailingBuilder: (row, field) =>
              row.center.isPermanentlyClosed &&
                  field == DiveCenterField.centerName
              ? const DiveCenterClosedTag()
              : null,
        );
      },
    );
  }

  Widget _buildCompactAppBar(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          const SizedBox(width: 8),
          // Expanded, and no Spacer: the title must be the row's only flexible
          // child, or Spacer takes half the free space and the leftover half
          // lands after the last icon (see trip_list_content for the detail).
          // This bar is the most crowded of the five: map, search, sort, query
          // filter and overflow, which is why the gap was small enough here to
          // look right-aligned while still being wrong.
          Expanded(
            child: FeatureAppBarTitle(
              featureId: 'dive-centers',
              title: context.l10n.diveCenters_title,
              subtitle: diveCenterListCountLabel(context, ref),
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          // Map toggle: shown in detailed/compact mode only.
          // In table mode, TableModeLayout manages the map toggle.
          if (widget.onMapViewToggle != null)
            MapViewToggleButton(
              isActive: widget.isMapViewActive,
              onToggle: widget.onMapViewToggle!,
            )
          else if (ref.read(diveCenterListViewModeProvider) !=
              ListViewMode.table)
            IconButton(
              icon: const Icon(Icons.map, size: 20),
              tooltip: context.l10n.diveCenters_tooltip_mapView,
              onPressed: () => context.push('/dive-centers/map'),
            ),
          EntitySearchAction(
            subject: QuerySubject.centers,
            active: ref.watch(diveCenterQueryProvider) != null,
            tooltip: context.l10n.diveCenters_tooltip_search,
            compact: true,
          ),
          IconButton(
            icon: const Icon(Icons.sort, size: 20),
            tooltip: context.l10n.diveCenters_tooltip_sort,
            onPressed: () => _showSortSheet(context),
          ),
          QueryFilterAction(
            provider: diveCenterQueryProvider,
            subject: QuerySubject.centers,
            root: diveCenterQueryEntity,
            compact: true,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, size: 20),
            tooltip: context.l10n.diveCenters_tooltip_moreOptions,
            onSelected: (value) {
              if (value == 'import') {
                context.push('/dive-centers/import');
              } else if (value.startsWith('view_')) {
                final mode = ListViewMode.fromName(
                  value.replaceFirst('view_', ''),
                );
                ref
                    .read(settingsProvider.notifier)
                    .setDiveCenterListViewMode(mode);
              }
            },
            itemBuilder: (context) {
              final currentMode = ref.read(diveCenterListViewModeProvider);
              return [
                ...selectItemsMenuEntries(
                  context,
                  onSelect: _selection.enterExplicit,
                ),
                ...ListViewModeToggle.menuItems(
                  context,
                  currentMode: currentMode,
                  modes: const [
                    ListViewMode.detailed,
                    ListViewMode.compact,
                    ListViewMode.table,
                  ],
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: 'import',
                  child: Text(context.l10n.diveCenters_action_import),
                ),
              ];
            },
          ),
        ],
      ),
    );
  }

  void _showSortSheet(BuildContext context) {
    final sort = ref.read(diveCenterSortProvider);
    showSortBottomSheet<DiveCenterSortField>(
      context: context,
      title: context.l10n.diveCenters_sort_title,
      currentField: sort.field,
      currentDirection: sort.direction,
      fields: DiveCenterSortField.values,
      getFieldDisplayName: (field) => field.localizedName(context.l10n),
      getFieldIcon: (field) => field.icon,
      onSortChanged: (field, direction) {
        ref
            .read(settingsProvider.notifier)
            .setDiveCenterSort(SortState(field: field, direction: direction));
      },
    );
  }

  Widget _buildCenterList(
    BuildContext context,
    WidgetRef ref,
    List<DiveCenter> centers,
  ) {
    final viewMode = ref.watch(diveCenterListViewModeProvider);

    return RefreshIndicator(
      onRefresh: () =>
          ref.read(diveCenterListNotifierProvider.notifier).refresh(),
      child: KeyboardListNavigator(
        keys: [for (final c in centers) c.id],
        currentKey:
            widget.selectedId ?? ref.watch(highlightedDiveCenterIdProvider),
        onMove: (id) => moveListCursor(
          context,
          canOpen: !_isSelectionMode && widget.onItemSelected != null,
          open: () => _handleRowTap(centers.firstWhere((c) => c.id == id)),
          highlight: () =>
              ref.read(highlightedDiveCenterIdProvider.notifier).state = id,
        ),
        onActivate: (id) =>
            _handleRowTap(centers.firstWhere((c) => c.id == id)),
        child: ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.only(bottom: 80),
          itemCount: centers.length,
          itemBuilder: (context, index) {
            final center = centers[index];
            final isSelected =
                widget.selectedId == center.id ||
                ref.watch(highlightedDiveCenterIdProvider) == center.id;
            final diveCountAsync = ref.watch(
              diveCenterDiveCountProvider(center.id),
            );
            final diveCount = diveCountAsync.valueOrNull ?? 0;
            final isChecked = _selectedIds.contains(center.id);
            void onCheckChanged(bool _) => _selection.toggle(center.id);
            final tile = switch (viewMode) {
              ListViewMode.detailed => DiveCenterListTile(
                center: center,
                isSelected: isSelected,
                onTap: () => _handleRowTap(center),
                isSelectionMode: _isSelectionMode,
                isChecked: isChecked,
                onCheckChanged: onCheckChanged,
              ),
              ListViewMode.compact => CompactDiveCenterListTile(
                center: center,
                diveCount: diveCount,
                singleDivePrice: singleDivePriceLabel(
                  ref.watch(singleDivePricesProvider).value?[center.id],
                  ref.watch(defaultCurrencyProvider),
                ),
                isSelected: isSelected,
                onTap: () => _handleRowTap(center),
                isSelectionMode: _isSelectionMode,
                isChecked: isChecked,
                onCheckChanged: onCheckChanged,
              ),
              ListViewMode.dense ||
              ListViewMode.table => DenseDiveCenterListTile(
                center: center,
                diveCount: diveCount,
                isSelected: isSelected,
                onTap: () => _handleRowTap(center),
                isSelectionMode: _isSelectionMode,
                isChecked: isChecked,
                onCheckChanged: onCheckChanged,
              ),
            };
            return KeyboardListItem(navigationKey: center.id, child: tile);
          },
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    // A query that hid every row is not "nothing here yet".
    if (ref.watch(diveCenterQueryProvider) != null) {
      return QueryNoMatchState(onClear: () => _setQuery(null));
    }
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.store_outlined,
            size: 64,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(height: 16),
          Text(
            context.l10n.diveCenters_empty_title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: Theme.of(context).colorScheme.outline,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            context.l10n.diveCenters_empty_subtitle,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.outline,
            ),
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Hidden beside an open form: it reads as the form's submit
              // button but only reopens the create form (issue #3192).
              if (!MasterDetailFormScope.isFormOpenOf(context)) ...[
                FilledButton.icon(
                  onPressed: () {
                    if (ResponsiveBreakpoints.isMasterDetail(context)) {
                      final routerState = GoRouterState.of(context);
                      context.go('${routerState.uri.path}?mode=new');
                    } else {
                      openNewDiveCenter(context);
                    }
                  },
                  icon: const Icon(Icons.add),
                  label: Text(context.l10n.diveCenters_empty_button),
                ),
                const SizedBox(width: 12),
              ],
              OutlinedButton.icon(
                onPressed: () => context.push('/dive-centers/import'),
                icon: const Icon(Icons.download),
                label: Text(context.l10n.diveCenters_action_import),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState(BuildContext context, Object error) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.error_outline, size: 48, color: Colors.red),
          const SizedBox(height: 16),
          Text(context.l10n.diveCenters_error_generic(error.toString())),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: () {
              // An id-set error shows here too: run the query again as well.
              ref.invalidate(entityQueryIdsProvider);
              ref.read(diveCenterListNotifierProvider.notifier).refresh();
            },
            child: Text(context.l10n.diveCenters_action_retry),
          ),
        ],
      ),
    );
  }
}

/// List tile widget for a dive center
class DiveCenterListTile extends ConsumerWidget {
  final DiveCenter center;
  final bool isSelected;
  final VoidCallback? onTap;
  final bool isSelectionMode;
  final bool isChecked;
  final ValueChanged<bool>? onCheckChanged;

  const DiveCenterListTile({
    super.key,
    required this.center,
    this.isSelected = false,
    this.onTap,
    this.isSelectionMode = false,
    this.isChecked = false,
    this.onCheckChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final diveCountAsync = ref.watch(diveCenterDiveCountProvider(center.id));
    final singleDivePrice = singleDivePriceLabel(
      ref.watch(singleDivePricesProvider).value?[center.id],
      ref.watch(defaultCurrencyProvider),
    );

    final card = Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      color: isSelected
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.5)
          : null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(kRecordCardDetailedPadding),
          child: Row(
            children: [
              // Logo or store icon, which becomes the checkbox in selection
              // mode.
              SelectionLeading(
                isSelectionMode: isSelectionMode,
                isChecked: isChecked,
                onChanged: onCheckChanged,
                child: DiveCenterAvatar(
                  logo: center.logo,
                  radius: 24,
                  shape: DiveCenterAvatarShape.roundedSquare,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DiveCenterNameWithTag(
                      closed: center.isPermanentlyClosed,
                      name: Text(
                        center.name,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    if (center.fullLocationString != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            size: 16,
                            color: theme.colorScheme.outline,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              center.fullLocationString!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.outline,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (center.affiliations.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        center.affiliationsDisplay,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (center.rating != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.star,
                          size: 16,
                          color: Colors.amber.shade700,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          formatRatingForDisplay(center.rating!),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 4),
                  diveCountAsync.when(
                    data: (count) => Text(
                      context.l10n.diveCenters_label_diveCount(count),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.outline,
                      ),
                    ),
                    loading: () => const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    error: (e, s) => const SizedBox(),
                  ),
                  // Its single-dive price, for comparing centres (#5286).
                  if (singleDivePrice case final price?) ...[
                    const SizedBox(height: Spacing.s4),
                    Text(
                      context.l10n.diveCenters_prices_perDive(price),
                      key: ValueKey('center-price-${center.id}'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
              RecordListChevron(color: theme.colorScheme.outline),
            ],
          ),
        ),
      ),
    );
    // A permanently closed center stays listed, greyed (#3379).
    return greyIfClosed(closed: center.isPermanentlyClosed, child: card);
  }
}
