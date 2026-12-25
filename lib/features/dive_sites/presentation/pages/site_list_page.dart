import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/query/presentation/widgets/entity_search_action.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/constants/sort_options_display.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/features/dive_sites/domain/constants/site_field.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_filter_sheet.dart';
import 'package:submersion/features/dive_sites/domain/services/site_location_backfill_service.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_location_backfill_dialog.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/table_selection_owner.dart';
import 'package:submersion/shared/widgets/entity_table/entity_table_column_picker.dart';
import 'package:submersion/shared/widgets/list_view_mode_toggle.dart';
import 'package:submersion/shared/widgets/logbook_menu.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_scaffold.dart';
import 'package:submersion/shared/widgets/master_detail/remembered_selection.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/shared/widgets/sort_bottom_sheet.dart';
import 'package:submersion/shared/widgets/table_mode_layout/table_mode_layout.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/catalogue_gap_notice.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_list_content.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_map_content.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_summary_widget.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_detail_page.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_edit_routes.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_list_count_provider.dart';
import 'package:submersion/features/settings/presentation/providers/list_arrangement_writes.dart';

class SiteListPage extends ConsumerStatefulWidget {
  const SiteListPage({super.key});

  @override
  ConsumerState<SiteListPage> createState() => _SiteListPageState();
}

class _SiteListPageState extends ConsumerState<SiteListPage>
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

  /// Leaves a pane whose site was just deleted: drops the selection from the
  /// URL and the list's highlight, which would otherwise keep pointing at a
  /// site that no longer exists.
  void _leaveDeletedSite(BuildContext context) {
    ref.read(highlightedSiteIdProvider.notifier).state = null;
    context.go(GoRouterState.of(context).uri.path);
  }

  @override
  Widget build(BuildContext context) {
    final fab = !offersLogbookChanges
        ? null
        : FloatingActionButton.extended(
            onPressed: () {
              final isDesktop = ResponsiveBreakpoints.isMasterDetail(context);
              final viewMode = ref.read(siteListViewModeProvider);
              if (isDesktop && viewMode != ListViewMode.table) {
                final state = GoRouterState.of(context);
                final currentPath = state.uri.path;
                context.go('$currentPath?mode=new');
              } else {
                openNewSite(context);
              }
            },
            tooltip: context.l10n.diveSites_fab_tooltip,
            icon: const Icon(Icons.add_location),
            label: Text(context.l10n.diveSites_fab_label),
          );

    resetTableSelectionOffTable(siteListViewModeProvider);

    // Table mode: use shared TableModeLayout for full-width table with
    // optional detail pane and map.
    final viewMode = ref.watch(siteListViewModeProvider);
    if (viewMode == ListViewMode.table) {
      return TableModeLayout(
        sectionKey: 'sites',
        rememberedSelectedId: ref.watch(rememberedSiteIdProvider),
        appBarTitle: context.l10n.nav_sites,
        appBarSubtitle: siteListCountLabel(context, ref),
        tableContent: SiteListContent(
          showAppBar: false,
          selectionController: tableSelection,
        ),
        detailBuilder: (context, id) => SiteDetailPage(
          siteId: id,
          embedded: true,
          onDeleted: () => _leaveDeletedSite(context),
        ),
        summaryBuilder: (context) => const SiteSummaryWidget(),
        editBuilder: (context, id, onSaved, onCancel) => siteEditPane(
          context,
          id,
          onSaved,
          onCancel,
          onDeleted: () => _leaveDeletedSite(context),
        ),
        createBuilder: newSitePane,
        mapContent: SiteMapContent(
          selectedId: ref.watch(highlightedSiteIdProvider),
          onItemSelected: (siteId) {
            ref.read(highlightedSiteIdProvider.notifier).state = siteId;
          },
          onDetailsTap: (siteId) => context.push('/sites/$siteId'),
        ),
        selectedId: ref.watch(highlightedSiteIdProvider),
        onEntitySelected: (id) {
          ref.read(highlightedSiteIdProvider.notifier).state = id;
        },
        isMapViewActive: _isMapView,
        onMapViewToggle: _toggleMapView,
        columnSettingsAction: IconButton(
          icon: const Icon(Icons.view_column_outlined),
          tooltip: context.l10n.columnConfig_tooltip_columnSettings,
          onPressed: () => showEntityTableColumnPicker<SiteField>(
            context,
            configProvider: siteTableConfigProvider,
            adapter: SiteFieldAdapter.instance,
          ),
        ),
        appBarActions: [
          EntitySearchAction(
            subject: QuerySubject.sites,
            active: ref.watch(siteFilterProvider).query != null,
            tooltip: context.l10n.diveSites_list_tooltip_searchSites,
            compact: true,
          ),
          IconButton(
            icon: Badge(
              isLabelVisible: ref.watch(siteFilterProvider).hasActiveFilters,
              child: const Icon(Icons.filter_list, size: 20),
            ),
            tooltip: context.l10n.diveSites_list_tooltip_filterSites,
            onPressed: () {
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (_) => SiteFilterSheet(ref: ref),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.sort, size: 20),
            tooltip: context.l10n.diveSites_list_tooltip_sort,
            onPressed: () {
              final sort = ref.read(siteSortProvider);
              showSortBottomSheet<SiteSortField>(
                context: context,
                title: context.l10n.diveSites_list_sort_title,
                currentField: sort.field,
                currentDirection: sort.direction,
                fields: SiteSortField.values,
                getFieldDisplayName: (field) =>
                    field.localizedName(context.l10n),
                getFieldIcon: (field) => field.icon,
                onSortChanged: (field, direction) {
                  ref
                      .read(settingsProvider.notifier)
                      .setSiteSort(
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
                ref.read(settingsProvider.notifier).setSiteListViewMode(mode);
              } else if (value == 'fill_location_details') {
                unawaited(
                  showSiteLocationBackfillFlow(
                    context,
                    ref,
                    mode: SiteLocationLookupMode.fillMissing,
                  ),
                );
              } else if (value == kCatalogueReviewMenuValue) {
                context.push(kCatalogueReviewRoute);
              } else if (value == 'refresh_place_names') {
                unawaited(
                  showSiteLocationBackfillFlow(
                    context,
                    ref,
                    mode: SiteLocationLookupMode.refreshAll,
                  ),
                );
              }
            },
            itemBuilder: (context) {
              final currentMode = ref.read(siteListViewModeProvider);
              return logbookMenuEntries(
                [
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
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'fill_location_details',
                    child: ListTile(
                      leading: const Icon(Icons.travel_explore),
                      title: Text(
                        context.l10n.diveSites_list_menu_fillLocationDetails,
                      ),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'refresh_place_names',
                    child: ListTile(
                      leading: const Icon(Icons.translate),
                      title: Text(
                        context.l10n.diveSites_list_menu_refreshPlaceNames,
                      ),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  catalogueReviewMenuItem(context),
                ],
                changing: const {
                  'fill_location_details',
                  'refresh_place_names',
                  kCatalogueReviewMenuValue,
                },
              );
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
          sectionId: RecordListSection.sites,
          rememberedSelectedId: ref.watch(rememberedSiteIdProvider),
          masterBuilder: (context, onItemSelected, selectedId) =>
              SiteListContent(
                onItemSelected: onItemSelected,
                selectedId: selectedId,
                showAppBar: false,
                isMapViewActive: _isMapView,
                onMapViewToggle: _toggleMapView,
              ),
          detailBuilder: (context, id) => SiteDetailPage(
            siteId: id,
            embedded: true,
            onDeleted: () => _leaveDeletedSite(context),
          ),
          summaryBuilder: (context) => const SiteSummaryWidget(),
          mapBuilder: (context, selectedId, onItemSelected) => SiteMapContent(
            selectedId: selectedId,
            onItemSelected: onItemSelected,
            onDetailsTap: (siteId) {
              // Exit map view and show detail pane for the selected site
              final state = GoRouterState.of(context);
              final currentPath = state.uri.path;
              context.go('$currentPath?selected=$siteId');
            },
          ),
          editBuilder: (context, id, onSaved, onCancel) => siteEditPane(
            context,
            id,
            onSaved,
            onCancel,
            onDeleted: () => _leaveDeletedSite(context),
          ),
          createBuilder: newSitePane,
          floatingActionButton: fab,
        ),
      );
    }

    // Mobile: Use list content with full scaffold
    return FocusTraversalGroup(
      child: SiteListContent(showAppBar: true, floatingActionButton: fab),
    );
  }
}
