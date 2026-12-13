import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/router/list_return_scope.dart';
import 'package:submersion/core/router/pushed_route.dart';
import 'package:submersion/core/router/section_navigation.dart';
import 'package:submersion/features/dive_log/presentation/widgets/search/dive_search_action.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_prefill.dart';
import 'package:submersion/features/data_quality/presentation/providers/data_quality_providers.dart';
import 'package:submersion/features/dive_log/presentation/navigation/open_dive_list.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_detail_page.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_create_builder.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_edit_routes.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_list_count_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_scrubber_providers.dart';
import 'package:submersion/features/weather/presentation/widgets/fetch_conditions_menu_item.dart';
import 'package:submersion/features/dive_log/presentation/providers/highlight_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/add_dive_bottom_sheet.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_add_fab.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_content.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_map_content.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_numbering_dialog.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_panel.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_summary_widget.dart';
import 'package:submersion/features/dive_log/presentation/widgets/table_column_picker.dart';
import 'package:submersion/features/media/presentation/providers/lightroom_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_batch_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/find_species_batch_flow.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/table_selection_owner.dart';
import 'package:submersion/shared/widgets/list_view_mode_toggle.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_scaffold.dart';
import 'package:submersion/shared/widgets/master_detail/remembered_selection.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/shared/widgets/table_mode_layout/table_mode_layout.dart';

export 'package:submersion/features/dive_log/presentation/widgets/dive_list_tile.dart';

/// Main dive list page with master-detail layout on desktop.
///
/// On desktop (>=800px): Shows a split view with list on left, detail/summary on right.
/// On narrower screens (<800px): Shows the list with navigation to detail pages.
class DiveListPage extends ConsumerStatefulWidget {
  const DiveListPage({super.key, this.returnTo});

  /// Set when this list was pushed by `openDiveList`: what to put back when
  /// it goes away. Null for the Dives tab itself.
  final DiveListReturn? returnTo;

  @override
  ConsumerState<DiveListPage> createState() => _DiveListPageState();
}

class _DiveListPageState extends ConsumerState<DiveListPage>
    with TableSelectionOwner {
  /// Tracks the selected dive ID for mobile map view info card
  String? _mobileMapSelectedDiveId;

  @override
  void initState() {
    super.initState();
    // Home-tab startup hook for the Lightroom auto-poll: the provider
    // itself gates on account, toggle, and a 6-hour interval, and catches
    // every failure, so this read is fire-and-forget.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(lightroomAutoPollProvider);
    });
  }

  bool get _isMapView {
    final state = GoRouterState.of(context);
    return state.uri.queryParameters['view'] == 'map';
  }

  void _showAddDiveSheet(BuildContext context) {
    if (ref.read(diveListScrubbingProvider)) return;
    final isDesktop = ResponsiveBreakpoints.isMasterDetail(context);
    final viewMode = ref.read(diveListViewModeProvider);
    showAddDiveBottomSheet(
      context: context,
      onLogManually: () {
        // Table mode uses full-width layout (no detail pane), so always push
        if (isDesktop && viewMode != ListViewMode.table) {
          final state = GoRouterState.of(context);
          final currentPath = state.uri.path;
          context.goInPlaceGuarded('$currentPath?mode=new');
        } else {
          context.push('/dives/new');
        }
      },
      onPlanDive: () =>
          context.push('/dives/new', extra: const DivePrefill(isPlanned: true)),
    );
  }

  void _toggleMapView() {
    final state = GoRouterState.of(context);
    final currentPath = state.uri.path;
    final selectedId = state.uri.queryParameters['selected'];

    if (_isMapView) {
      // Switch back to detail view
      if (selectedId != null) {
        context.goInPlaceGuarded('$currentPath?selected=$selectedId');
      } else {
        context.goInPlaceGuarded(currentPath);
      }
    } else {
      // Switch to map view, which replaces the pane's dive: a sitting
      // there is asked about first (issue #4527).
      if (selectedId != null) {
        context.goInPlaceGuarded('$currentPath?selected=$selectedId&view=map');
      } else {
        context.goInPlaceGuarded('$currentPath?view=map');
      }
    }
  }

  @override
  Widget build(BuildContext context) =>
      ListReturnScope(returnTo: widget.returnTo, child: _buildPage(context));

  Widget _buildPage(BuildContext context) {
    // Clear mobile map selection when filters change to avoid stale state
    ref.listen<DiveFilterState>(diveFilterProvider, (previous, next) {
      if (_mobileMapSelectedDiveId != null) {
        setState(() => _mobileMapSelectedDiveId = null);
      }
    });

    // Use desktop breakpoint (800px) to show master-detail when NavigationRail appears
    final showMasterDetail = ResponsiveBreakpoints.isMasterDetail(context);

    final fab = DiveListAddFab(onPressed: () => _showAddDiveSheet(context));

    resetTableSelectionOffTable(diveListViewModeProvider);

    // Table mode: use shared TableModeLayout for full-width table with
    // optional detail pane, map, and profile panel.
    final viewMode = ref.watch(diveListViewModeProvider);
    if (viewMode == ListViewMode.table) {
      final showProfile = ref.watch(showProfilePanelProvider);
      // Watched here, not read in the menu: the installed pack is read only
      // once something listens (issue #5127).
      final canFindSpecies = ref.watch(speciesBatchAvailableProvider);

      return TableModeLayout(
        sectionKey: 'dives',
        // The table holds every dive the filter selects, so the dive is
        // looked up there rather than paged for.
        rememberedSelectedId: rememberedListedId(
          items: ref.watch(allDivesForTableProvider),
          rememberedId: ref.watch(highlightedDiveIdProvider),
          idOf: (dive) => dive.id,
        ),
        appBarTitle: context.l10n.nav_dives,
        appBarSubtitle: diveCountSubtitle(
          context,
          ref.watch(diveTableCountProvider),
        ),
        tableContent: DiveListContent(
          showAppBar: false,
          selectionController: tableSelection,
        ),
        detailBuilder: (context, id) {
          final state = GoRouterState.of(context);
          final rawSiteId = state.uri.queryParameters['site'];
          final siteId = (rawSiteId == null || rawSiteId.isEmpty)
              ? null
              : rawSiteId;
          return DiveDetailPage(
            diveId: id,
            embedded: true,
            embeddedSiteId: siteId,
            onCloseEmbeddedSite: () {
              final state = GoRouterState.of(context);
              final params = Map<String, String>.from(
                state.uri.queryParameters,
              );
              params.remove('site');
              context.goInPlace(
                Uri(path: state.uri.path, queryParameters: params).toString(),
              );
            },
            onDeleted: () {
              final state = GoRouterState.of(context);
              context.goInPlace(state.uri.path);
            },
          );
        },
        summaryBuilder: (context) => const DiveSummaryWidget(),
        editBuilder: (context, id, onSaved, onCancel) =>
            unlockedDivePane(context, id, onCancel),
        createBuilder: newDivePaneBuilder(),
        mapContent: DiveMapContent(
          selectedId: ref.watch(highlightedDiveIdProvider),
          onItemSelected: (diveId) {
            ref.read(highlightedDiveIdProvider.notifier).state = diveId;
          },
          onDetailsTap: (diveId) => context.push('/dives/$diveId'),
        ),
        profilePanelContent: const DiveProfilePanel(),
        showProfilePanel: showProfile,
        onProfileToggled: () {
          final newValue = !ref.read(showProfilePanelProvider);
          ref.read(showProfilePanelProvider.notifier).state = newValue;
          ref
              .read(settingsProvider.notifier)
              .setShowProfilePanelInTableView(newValue);
        },
        selectedId: ref.watch(highlightedDiveIdProvider),
        onEntitySelected: (id) {
          ref.read(highlightedDiveIdProvider.notifier).state = id;
        },
        isMapViewActive: _isMapView,
        onMapViewToggle: _toggleMapView,
        columnSettingsAction: IconButton(
          icon: const Icon(Icons.view_column_outlined),
          tooltip: context.l10n.columnConfig_tooltip_columnSettings,
          onPressed: () => showTableColumnPicker(context),
        ),
        appBarActions: [
          const DiveSearchAction(iconSize: 20),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, size: 20),
            onSelected: (value) {
              if (value == 'match_sites') {
                context.push('/dives/match-sites');
              } else if (value == 'numbering') {
                showDiveNumberingDialog(context);
              } else if (value == 'data_quality') {
                context.push('/dives/quality');
              } else if (value == fetchConditionsMenuValue) {
                logFailure(
                  fetchConditionsForLogbook(context, ref),
                  _DiveListPageState,
                  'fetch conditions for all dives',
                );
              } else if (value == 'find_species') {
                logFailure(
                  findSpeciesInLogbook(context),
                  _DiveListPageState,
                  'find species in all dives',
                );
              } else if (value.startsWith('view_')) {
                final mode = ListViewMode.fromName(
                  value.replaceFirst('view_', ''),
                );
                ref.read(settingsProvider.notifier).setDiveListViewMode(mode);
              }
            },
            itemBuilder: (context) {
              final currentMode = ref.read(diveListViewModeProvider);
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
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: 'numbering',
                  child: Row(
                    children: [
                      const Icon(Icons.format_list_numbered, size: 20),
                      const SizedBox(width: 12),
                      Text(context.l10n.diveLog_listPage_menuDiveNumbering),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'match_sites',
                  child: Row(
                    children: [
                      const Icon(Icons.add_location_alt_outlined, size: 20),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          context.l10n.diveLog_listPage_menuMatchSites,
                        ),
                      ),
                    ],
                  ),
                ),
                fetchConditionsMenuItem(context, iconSize: 20),
                // Issue #5127: where this device can run the models.
                ?findSpeciesInLogbookMenuItem(
                  context,
                  available: canFindSpecies,
                  iconSize: 20,
                ),
                PopupMenuItem(
                  value: 'data_quality',
                  child: Row(
                    children: [
                      const Icon(Icons.rule, size: 20),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(context.l10n.dataQuality_badge_tooltip),
                      ),
                      Builder(
                        builder: (context) {
                          final count =
                              ref
                                  .watch(openQualityFindingsCountProvider)
                                  .value ??
                              0;
                          if (count == 0) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: Badge(label: Text('$count')),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ];
            },
          ),
        ],
        floatingActionButton: fab,
      );
    }

    if (showMasterDetail) {
      // Desktop: Use master-detail layout
      return MasterDetailScaffold(
        sectionId: RecordListSection.dives,
        rememberedSelectedId: ref.watch(rememberedDiveIdProvider),
        masterBuilder: (context, onItemSelected, selectedId) => DiveListContent(
          onItemSelected: onItemSelected,
          selectedId: selectedId,
          showAppBar: false,
          showBackButton: isPushedRoute(context),
          isMapViewActive: _isMapView,
          onMapViewToggle: _toggleMapView,
        ),
        detailBuilder: (context, diveId) {
          final state = GoRouterState.of(context);
          final rawSiteId = state.uri.queryParameters['site'];
          final siteId = (rawSiteId == null || rawSiteId.isEmpty)
              ? null
              : rawSiteId;
          return DiveDetailPage(
            diveId: diveId,
            embedded: true,
            embeddedSiteId: siteId,
            onCloseEmbeddedSite: () {
              final state = GoRouterState.of(context);
              final params = Map<String, String>.from(
                state.uri.queryParameters,
              );
              params.remove('site');
              context.goInPlace(
                Uri(path: state.uri.path, queryParameters: params).toString(),
              );
            },
            onDeleted: () {
              // Clear selection when dive is deleted
              final state = GoRouterState.of(context);
              context.goInPlace(state.uri.path);
            },
          );
        },
        summaryBuilder: (context) => const DiveSummaryWidget(),
        mapBuilder: (context, selectedId, onItemSelected) => DiveMapContent(
          selectedId: selectedId,
          onItemSelected: onItemSelected,
          onDetailsTap: (diveId) {
            // Exit map view and show detail pane for the selected dive
            final state = GoRouterState.of(context);
            final currentPath = state.uri.path;
            context.goInPlaceGuarded('$currentPath?selected=$diveId');
          },
        ),
        editBuilder: (context, id, onSaved, onCancel) {
          final state = GoRouterState.of(context);
          final siteId = state.uri.queryParameters['site'];
          if (siteId != null && siteId.isNotEmpty) {
            /// [state]'s address with [drop] taken out of its query.
            void replaceWithout(Set<String> drop) {
              final params = {
                for (final entry in state.uri.queryParameters.entries)
                  if (!drop.contains(entry.key)) entry.key: entry.value,
              };
              context.replace(
                Uri(path: state.uri.path, queryParameters: params).toString(),
              );
            }

            // 'selected' stays the dive (passed as 'id' here): the site is
            // shown in its place, and leaving the site returns to it.
            return siteInDivesPane(
              context,
              siteId,
              // Back to the site in view mode, its id kept.
              onCancel: () => replaceWithout({'mode'}),
              // Back to the dive the site was opened from.
              onClose: () => replaceWithout({'mode', 'site'}),
              // The site is gone, so return to the dive it was opened from.
              onDeleted: () => replaceWithout({'mode', 'site'}),
            );
          }
          return unlockedDivePane(context, id, onCancel);
        },
        createBuilder: newDivePaneBuilder(),
        floatingActionButton: fab,
        onFabPressed: () => _showAddDiveSheet(context),
      );
    }

    // Mobile: Check if map view is requested
    if (_isMapView) {
      // A pushed map (a trip's "View on map") returns where it came from,
      // labelled as a plain Back; the Dives tab's own map returns to its list.
      final pushed = isPushedRoute(context);
      return Scaffold(
        appBar: AppBar(
          title: Text(context.l10n.diveLog_listPage_appBar_diveMap),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: pushed
                ? MaterialLocalizations.of(context).backButtonTooltip
                : context.l10n.diveLog_listPage_tooltip_backToDiveList,
            onPressed: () => pushed ? context.pop() : context.go('/dives'),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.list),
              tooltip: context.l10n.diveLog_listPage_tooltip_listView,
              onPressed: _toggleMapView,
            ),
          ],
        ),
        body: DiveMapContent(
          selectedId: _mobileMapSelectedDiveId,
          onItemSelected: (diveId) {
            setState(() => _mobileMapSelectedDiveId = diveId);
          },
          onDetailsTap: (diveId) => context.push('/dives/$diveId'),
        ),
        floatingActionButton: fab,
      );
    }

    // Mobile: Use standalone list content with full scaffold and FAB
    return DiveListContent(showAppBar: true, floatingActionButton: fab);
  }
}
