import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/query/presentation/widgets/entity_search_action.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/constants/sort_options_display.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/features/dive_centers/domain/constants/dive_center_field.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/table_selection_owner.dart';
import 'package:submersion/shared/widgets/entity_table/entity_table_column_picker.dart';
import 'package:submersion/shared/widgets/list_view_mode_toggle.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_scaffold.dart';
import 'package:submersion/shared/widgets/master_detail/remembered_selection.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/shared/widgets/sort_bottom_sheet.dart';
import 'package:submersion/shared/widgets/table_mode_layout/table_mode_layout.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_list_content.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_map_content.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_summary_widget.dart';
import 'package:submersion/features/dive_centers/presentation/pages/dive_center_detail_page.dart';
import 'package:submersion/features/dive_centers/presentation/pages/dive_center_edit_routes.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_query_providers.dart';
import 'package:submersion/features/dive_centers/query/dive_center_query_entity.dart';
import 'package:submersion/features/query/presentation/widgets/query_filter_sheet.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_list_count_provider.dart';
import 'package:submersion/features/settings/presentation/providers/list_arrangement_writes.dart';

class DiveCenterListPage extends ConsumerStatefulWidget {
  const DiveCenterListPage({super.key});

  @override
  ConsumerState<DiveCenterListPage> createState() => _DiveCenterListPageState();
}

class _DiveCenterListPageState extends ConsumerState<DiveCenterListPage>
    with TableSelectionOwner {
  bool get _isMapView {
    final state = GoRouterState.of(context);
    return state.uri.queryParameters['view'] == 'map';
  }

  void _toggleMapView() {
    final router = GoRouter.of(context);
    final state = GoRouterState.of(context);
    final currentPath = state.uri.path;
    final selectedId = state.uri.queryParameters['selected'];

    if (_isMapView) {
      // Switch back to detail view
      if (selectedId != null) {
        router.go('$currentPath?selected=$selectedId');
      } else {
        router.go(currentPath);
      }
    } else {
      // Switch to map view
      if (selectedId != null) {
        router.go('$currentPath?selected=$selectedId&view=map');
      } else {
        router.go('$currentPath?view=map');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final fab = !offersLogbookChanges
        ? null
        : FloatingActionButton.extended(
            onPressed: () {
              final isDesktop = ResponsiveBreakpoints.isMasterDetail(context);
              final viewMode = ref.read(diveCenterListViewModeProvider);
              if (isDesktop && viewMode != ListViewMode.table) {
                final state = GoRouterState.of(context);
                final currentPath = state.uri.path;
                context.go('$currentPath?mode=new');
              } else {
                openNewDiveCenter(context);
              }
            },
            tooltip: context.l10n.diveCenters_tooltip_addNew,
            icon: const Icon(Icons.add),
            label: Text(context.l10n.diveCenters_title_add),
          );

    resetTableSelectionOffTable(diveCenterListViewModeProvider);

    // Table mode: use shared TableModeLayout for full-width table with
    // optional detail pane and map.
    final viewMode = ref.watch(diveCenterListViewModeProvider);
    if (viewMode == ListViewMode.table) {
      return TableModeLayout(
        sectionKey: 'diveCenters',
        paneSectionId: RecordListSection.diveCenters,
        rememberedSelectedId: ref.watch(rememberedDiveCenterIdProvider),
        appBarTitle: context.l10n.nav_diveCenters,
        appBarSubtitle: diveCenterListCountLabel(context, ref),
        tableContent: DiveCenterListContent(
          showAppBar: false,
          selectionController: tableSelection,
        ),
        detailBuilder: (context, centerId) => DiveCenterDetailPage(
          centerId: centerId,
          embedded: true,
          onDeleted: () {
            final state = GoRouterState.of(context);
            context.go(state.uri.path);
          },
        ),
        summaryBuilder: (context) => const DiveCenterSummaryWidget(),
        // The page opened unlocked (issue #4527).
        editBuilder: (context, centerId, onSaved, onCancel) =>
            diveCenterEditPane(
              context,
              centerId,
              onSaved,
              onCancel,
              onDeleted: () => context.go(GoRouterState.of(context).uri.path),
            ),
        // The page on a new centre (plan 11).
        createBuilder: (context, onSaved, onCancel) =>
            newDiveCenterPane(context, onSaved, onCancel),
        mapContent: DiveCenterMapContent(
          selectedId: ref.watch(highlightedDiveCenterIdProvider),
          onItemSelected: (centerId) {
            ref.read(highlightedDiveCenterIdProvider.notifier).state = centerId;
          },
          onDetailsTap: (centerId) => context.push('/dive-centers/$centerId'),
        ),
        selectedId: ref.watch(highlightedDiveCenterIdProvider),
        onEntitySelected: (id) {
          ref.read(highlightedDiveCenterIdProvider.notifier).state = id;
        },
        isMapViewActive: _isMapView,
        onMapViewToggle: _toggleMapView,
        columnSettingsAction: IconButton(
          icon: const Icon(Icons.view_column_outlined),
          tooltip: context.l10n.columnConfig_tooltip_columnSettings,
          onPressed: () => showEntityTableColumnPicker<DiveCenterField>(
            context,
            configProvider: diveCenterTableConfigProvider,
            adapter: DiveCenterFieldAdapter.instance,
          ),
        ),
        appBarActions: [
          EntitySearchAction(
            subject: QuerySubject.centers,
            active: ref.watch(diveCenterQueryProvider) != null,
            tooltip: context.l10n.diveCenters_tooltip_search,
            compact: true,
          ),
          QueryFilterAction(
            provider: diveCenterQueryProvider,
            subject: QuerySubject.centers,
            root: diveCenterQueryEntity,
            compact: true,
          ),
          IconButton(
            icon: const Icon(Icons.sort, size: 20),
            tooltip: context.l10n.diveCenters_tooltip_sort,
            onPressed: () {
              final sort = ref.read(diveCenterSortProvider);
              showSortBottomSheet<DiveCenterSortField>(
                context: context,
                title: context.l10n.diveCenters_sort_title,
                currentField: sort.field,
                currentDirection: sort.direction,
                fields: DiveCenterSortField.values,
                getFieldDisplayName: (field) =>
                    field.localizedName(context.l10n),
                getFieldIcon: (field) => field.icon,
                onSortChanged: (field, direction) {
                  ref
                      .read(settingsProvider.notifier)
                      .setDiveCenterSort(
                        SortState(field: field, direction: direction),
                      );
                },
              );
            },
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, size: 20),
            onSelected: (value) {
              if (value.startsWith('view_')) {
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
                ...tableSelectItemsEntries(context),
                ...ListViewModeToggle.menuItems(
                  context,
                  currentMode: currentMode,
                  modes: const [
                    ListViewMode.detailed,
                    ListViewMode.compact,
                    ListViewMode.table,
                  ],
                ),
              ];
            },
          ),
        ],
        floatingActionButton: fab,
      );
    }

    // Desktop: Use master-detail layout
    if (ResponsiveBreakpoints.isMasterDetail(context)) {
      return FocusTraversalGroup(
        child: MasterDetailScaffold(
          sectionId: RecordListSection.diveCenters,
          rememberedSelectedId: ref.watch(rememberedDiveCenterIdProvider),
          masterBuilder: (context, onItemSelected, selectedId) =>
              DiveCenterListContent(
                onItemSelected: onItemSelected,
                selectedId: selectedId,
                showAppBar: false,
                isMapViewActive: _isMapView,
                onMapViewToggle: _toggleMapView,
              ),
          detailBuilder: (context, centerId) => DiveCenterDetailPage(
            centerId: centerId,
            embedded: true,
            onDeleted: () {
              final state = GoRouterState.of(context);
              context.go(state.uri.path);
            },
          ),
          summaryBuilder: (context) => const DiveCenterSummaryWidget(),
          mapBuilder: (context, selectedId, onItemSelected) =>
              DiveCenterMapContent(
                selectedId: selectedId,
                onItemSelected: onItemSelected,
                onDetailsTap: (centerId) =>
                    context.push('/dive-centers/$centerId'),
              ),
          // The page opened unlocked (issue #4527).
          editBuilder: (context, centerId, onSaved, onCancel) =>
              diveCenterEditPane(
                context,
                centerId,
                onSaved,
                onCancel,
                onDeleted: () => context.go(GoRouterState.of(context).uri.path),
              ),
          // The page on a new centre (plan 11).
          createBuilder: (context, onSaved, onCancel) =>
              newDiveCenterPane(context, onSaved, onCancel),
          floatingActionButton: fab,
        ),
      );
    }

    // Mobile: Use list content with full scaffold
    return FocusTraversalGroup(
      child: DiveCenterListContent(showAppBar: true, floatingActionButton: fab),
    );
  }
}
