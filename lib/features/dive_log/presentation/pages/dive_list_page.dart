import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/router/list_return_scope.dart';
import 'package:submersion/core/router/pushed_route.dart';
import 'package:submersion/core/router/section_navigation.dart';
import 'package:submersion/features/dive_log/presentation/widgets/search/dive_search_action.dart';
import 'package:submersion/core/constants/card_color.dart';
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/constants/map_tile_config.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/slippy_tiles.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_prefill.dart';
import 'package:submersion/features/dive_log/presentation/widgets/unfilled_dive_chip.dart';
import 'package:submersion/features/dive_log/presentation/widgets/safety_finding_badge.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/domain/services/estimated_profile.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_card_title.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_type_label_resolver.dart';
import 'package:submersion/features/data_quality/presentation/providers/data_quality_providers.dart';
import 'package:submersion/features/dive_log/presentation/navigation/open_dive_list.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_detail_page.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_create_builder.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_edit_routes.dart';
import 'package:submersion/features/dive_log/presentation/providers/card_photo_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_list_count_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_profile_batcher.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_scrubber_providers.dart';
import 'package:submersion/features/weather/presentation/widgets/fetch_conditions_menu_item.dart';
import 'package:submersion/features/dive_log/presentation/providers/highlight_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/view_config_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/add_dive_bottom_sheet.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_add_fab.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_content.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_mini_profile.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_map_content.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_numbering_dialog.dart';
import 'package:submersion/features/dive_log/presentation/widgets/estimated_profile_chart.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_panel.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_summary_widget.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_card_photo_background.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_card_stat_row.dart';
import 'package:submersion/features/dive_log/presentation/widgets/table_column_picker.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/lightroom_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_batch_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/find_species_batch_flow.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/widgets/tag_input_widget.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/selection_inset.dart';
import 'package:submersion/shared/selection/selection_leading.dart';
import 'package:submersion/shared/selection/table_selection_owner.dart';
import 'package:submersion/shared/utils/ink_centered_text_style.dart';
import 'package:submersion/shared/widgets/country_flag.dart';
import 'package:submersion/shared/widgets/list_view_mode_toggle.dart';
import 'package:submersion/shared/widgets/logbook_menu.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_scaffold.dart';
import 'package:submersion/shared/widgets/master_detail/remembered_selection.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/shared/widgets/entity_list_item.dart';
import 'package:submersion/shared/widgets/record_list_card.dart';
import 'package:submersion/shared/widgets/table_mode_layout/table_mode_layout.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/presentation/providers/cover_photo_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Compute a single map tile URL for the given lat/lng at [zoom], via the
/// shared slippy-map conversion.
String _tileUrl(double lat, double lng, int zoom, MapStyle style) {
  final tile = slippyTileOf(lat, lng, zoom);
  return MapTileConfig.tileUrl(style, zoom, tile.x, tile.y);
}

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
    // Home-tab startup hook for the connector auto-polls: each provider
    // itself gates on account, toggle, and a 6-hour interval, and catches
    // every failure, so this read is fire-and-forget.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(lightroomAutoPollProvider);
        ref.read(immichAutoPollProvider);
      }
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
  Widget build(BuildContext context) {
    final diverId = widget.returnTo?.diverId;
    return ProviderScope(
      overrides: [
        if (diverId != null)
          currentDiverIdProvider.overrideWith(
            (ref) => CurrentDiverIdNotifier.fixed(diverId),
          ),
      ],
      child: ListReturnScope(
        returnTo: widget.returnTo,
        child: _buildPage(context),
      ),
    );
  }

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
              return logbookMenuEntries(
                [
                  ...tableSelectItemsEntries(context, offersReading: true),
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
                ],
                changing: const {
                  'numbering',
                  'match_sites',
                  'data_quality',
                  'find_species',
                  fetchConditionsMenuValue,
                },
              );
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

/// List item widget for displaying a dive summary
class DiveListTile extends ConsumerWidget {
  final String diveId;
  final int diveNumber;

  /// The dive is planned and therefore unnumbered (issue #2002). Callers
  /// that pass a [summary] may leave this false: the summary's own flag is
  /// honoured too.
  final bool isPlanned;
  final DateTime dateTime;
  final String? siteName;
  final String? siteLocation;

  /// The site's country text and stored ISO code, for the flag beside
  /// [siteLocation] (issue #5001).
  final String? siteCountry;
  final String? siteCountryCode;
  final double? maxDepth;
  final Duration? duration;
  final double? waterTemp;
  final int? rating;
  final bool isFavorite;
  final List<Tag> tags;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;

  /// Currently open in the detail pane. Renders as a leading edge stripe.
  final bool isHighlighted;
  final bool isSelectionMode;

  /// In the current bulk selection. Renders as a fill tint plus the leading
  /// checkbox. Independent of [isHighlighted]: a row can be both.
  final bool isChecked;

  /// The dive's value for the active color attribute
  final double? colorValue;

  /// Min value in the current list for normalization
  final double? minValueInList;

  /// Max value in the current list for normalization
  final double? maxValueInList;

  /// Gradient start color (low value)
  final Color? gradientStartColor;

  /// Gradient end color (high value)
  final Color? gradientEndColor;

  /// Site location for map background
  final double? siteLatitude;
  final double? siteLongitude;

  /// Card margin override (defaults to horizontal: 16, vertical: 4)
  final EdgeInsetsGeometry? margin;

  /// Full dive summary used to render configurable extra fields.
  ///
  /// When provided and [detailedCardConfigProvider] has extra fields configured,
  /// an additional row of label:value pairs is rendered below the tags section.
  final DiveSummary? summary;

  /// Full Dive object for fields not available on DiveSummary (tanks, buddy,
  /// weights, SAC, etc.). When provided, extractFromDive is used for stat
  /// slots and extra fields, giving access to all fields.
  final Dive? fullDive;

  /// Resolves a dive-type slug to its localized label (issue #643).
  ///
  /// Built once per list by [watchDiveTypeLabelResolver] and threaded down, so
  /// the card neither watches `diveTypesProvider` nor rebuilds a lookup map per
  /// row. When omitted, a Dive Type slot or extra field falls back to the
  /// English slug capitalization, matching the locale-independent export path.
  final DiveTypeLabelResolver? diveTypeLabelResolver;

  /// Resolves a dive-type slug to its short-form abbreviation, for the badge
  /// row on the stat line (mirrors the dive detail header's type badges).
  /// When omitted, badges fall back to the slug's capitalization.
  final DiveTypeLabelResolver? diveTypeShortLabelResolver;

  /// Whether a dive-type slug's badge should appear in the badge row
  /// (issue #1269 follow-up). When omitted, every type is shown.
  final DiveTypeListVisibilityPredicate? diveTypeListVisibilityPredicate;

  /// Sorts the dive's type ids into the diver's own order of dive types for
  /// the badge row (issue #5418). When omitted, badges keep the order the
  /// types were added to the dive.
  final DiveTypeIdOrder? diveTypeIdOrder;

  const DiveListTile({
    super.key,
    required this.diveId,
    required this.diveNumber,
    this.isPlanned = false,
    required this.dateTime,
    this.siteName,
    this.siteLocation,
    this.siteCountry,
    this.siteCountryCode,
    this.maxDepth,
    this.duration,
    this.waterTemp,
    this.rating,
    this.isFavorite = false,
    this.tags = const [],
    this.onTap,
    this.onDoubleTap,
    this.isHighlighted = false,
    this.isSelectionMode = false,
    this.isChecked = false,
    this.colorValue,
    this.minValueInList,
    this.maxValueInList,
    this.gradientStartColor,
    this.gradientEndColor,
    this.siteLatitude,
    this.siteLongitude,
    this.margin,
    this.summary,
    this.fullDive,
    this.diveTypeLabelResolver,
    this.diveTypeShortLabelResolver,
    this.diveTypeListVisibilityPredicate,
    this.diveTypeIdOrder,
  });

  /// Calculate background color based on the active color attribute
  Color? _getAttributeBackgroundColor() {
    return normalizeAndLerp(
      value: colorValue,
      min: minValueInList,
      max: maxValueInList,
      startColor: gradientStartColor ?? const Color(0xFF4DD0E1),
      endColor: gradientEndColor ?? const Color(0xFF0D1B2A),
    );
  }

  /// Check if map background should be shown
  bool get _hasLocation => siteLatitude != null && siteLongitude != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final units = ref.watch(unitFormatterProvider);
    // A Buddy or Dive Master slot lists people in the diver's role order,
    // as the dive detail's Buddies card does (issue #5938).
    final roleRanks = ref.watch(diveRoleRanksProvider);
    // This dive's entry only: every page load writes the cache once, and
    // watching the whole map re-rendered every card on screen for it (#3506).
    // The merge keeps existing entries' lists, so an unchanged entry selects
    // the identical list and the card stays put.
    final cached = ref.watch(
      batchProfileCacheProvider.select((cache) => cache[diveId]),
    );
    if (cached == null) ref.read(diveProfileBatcherProvider).request(diveId);
    final profile = cached ?? const <DiveProfilePoint>[];
    // A faded outline for a dive known to have no samples (#4112); not while
    // they load, or a recorded dive would flash an estimate first.
    final estimate = cached != null && cached.isEmpty
        ? EstimatedProfile.estimate(
            maxDepth: summary?.maxDepth,
            runtime: summary?.runtime,
            bottomTime: summary?.bottomTime,
          )
        : null;

    // Check if attribute-colored cards are enabled
    final colorAttribute = ref.watch(cardColorAttributeProvider);
    final showCardColors = colorAttribute != CardColorAttribute.none;
    // Check if map background is enabled
    final showMapBackground = ref.watch(showMapBackgroundOnDiveCardsProvider);
    final showPhotoBackground = ref.watch(
      showPhotoBackgroundOnDiveCardsProvider,
    );

    // A dive awaiting its computer data, a plan (issue #2002) or a draft
    // (issue #637): no number of its own, so the badge and the screen-reader
    // label leave the number out.
    final unfilledState = unfilledDiveStateOf(
      isPlanned: isPlanned || summary?.isPlanned == true,
      isDraft: summary?.isDraft == true,
      isOpenDraft: summary?.isOpenDraft == true,
    );
    // The chip follows the summary alone, as the planned chip did.
    final chipState = unfilledDiveStateOf(
      isPlanned: summary?.isPlanned == true,
      isDraft: summary?.isDraft == true,
      isOpenDraft: summary?.isOpenDraft == true,
    );

    // The active row carries a fill tint: checked in the bulk selection, or --
    // outside selection mode -- open in the detail pane. Inside selection mode
    // the fill belongs to the checked channel alone, so a highlighted but
    // unchecked row stays plain instead of reading as selected.
    final showsSelectionFill = isChecked || (isHighlighted && !isSelectionMode);

    // The cover the diver chose comes first, whatever the photo setting
    // says (issue #2023); then a photo of the dive (setting enabled + the
    // dive has one), then the map (setting enabled + location available).
    // The random photo is only watched with the setting on, so a log that
    // never uses it never reads its photos.
    final cover = showsSelectionFill
        ? null
        : ref.watch(
            coverCardPhotoProvider((owner: CoverOwner.dive, ownerId: diveId)),
          );
    final cardPhoto =
        cover ??
        (showPhotoBackground && !showsSelectionFill
            ? ref.watch(cardPhotoForDiveProvider(diveId))
            : null);
    final shouldShowPhoto = cardPhoto != null;
    final shouldShowMap =
        !shouldShowPhoto &&
        showMapBackground &&
        _hasLocation &&
        !showsSelectionFill;

    // Determine card background: selection takes priority, then attribute
    // coloring. Under a photo or a map the card itself is not coloured.
    final attributeColor =
        (showCardColors && !shouldShowMap && !shouldShowPhoto)
        ? _getAttributeBackgroundColor()
        : null;
    final cardColor = showsSelectionFill
        ? recordCardSelectionFill(colorScheme)
        : attributeColor;

    // Text colours follow the background the text sits on; under a map that
    // is the dark gradient overlay, under a photo the theme's overlay, not
    // the card.
    final textColors = RecordCardColors.forFill(
      colorScheme,
      shouldShowPhoto
          ? DiveCardPhotoScrim.textBase(Theme.of(context).brightness)
          : shouldShowMap
          ? const Color(0xFF1A1A2E)
          : cardColor,
    );
    final primaryTextColor = textColors.primaryText;
    // Over a photo on the light theme the faded secondary colour washes into
    // the picture, so the details take the title's colour there.
    final photoOnLight =
        shouldShowPhoto && Theme.of(context).brightness == Brightness.light;
    final secondaryTextColor = photoOnLight
        ? textColors.primaryText
        : textColors.secondaryText;
    final accentColor = textColors.accent;

    // Detailed card config: slots + extra fields
    final detailedConfig = ref.watch(detailedCardConfigProvider);
    final extraFields = detailedConfig.extraFields;

    // Resolve slot fields (fallback to defaults if no slots configured)
    DiveField slotField(String slotId, DiveField fallback) {
      for (final slot in detailedConfig.slots) {
        if (slot.slotId == slotId) return slot.field;
      }
      return fallback;
    }

    final stat1Field = slotField('stat1', DiveField.maxDepth);
    final stat2Field = slotField('stat2', DiveField.runtime);
    final titleField = slotField('title', DiveField.siteName);
    final dateField = slotField('date', DiveField.dateTime);

    final storedTypeIds = summary?.diveTypeIds ?? const <String>[];
    final diveTypeLabels = [
      for (final id in diveTypeIdOrder?.call(storedTypeIds) ?? storedTypeIds)
        if (diveTypeListVisibilityPredicate?.call(id) ?? true)
          (diveTypeShortLabelResolver ?? Dive.diveTypeDisplayName)(id),
    ];

    // A named dive leads with its name and keeps the site on the line below
    // (issue #5470).
    final namedTitle = namedDiveTitle(
      titleField: titleField,
      effectiveName: summary?.effectiveName,
      siteName: siteName,
    );

    // Resolve the title and date lines from their slot assignments, keeping
    // the legacy rendering when the slot holds its default field (mirrors
    // CompactDiveListTile).
    String buildTitleText() {
      if (namedTitle != null) return namedTitle.name;
      if (summary != null && titleField != DiveField.siteName) {
        final value = titleField.extractFromSummary(
          summary!,
          diveTypeLabel: diveTypeLabelResolver,
        );
        return titleField.formatValue(value, units);
      }
      return siteName ?? context.l10n.diveLog_listPage_unknownSite;
    }

    String buildDateText() {
      if (summary != null && dateField != DiveField.dateTime) {
        final value = dateField.extractFromSummary(
          summary!,
          diveTypeLabel: diveTypeLabelResolver,
        );
        return dateField.formatValue(value, units);
      }
      return units.formatDateTime(dateTime, l10n: context.l10n);
    }

    // Build the content widget (used in both map and non-map variants)
    Widget buildContent() {
      return LayoutBuilder(
        builder: (context, constraints) {
          // Calculate chart width based on available space
          // On narrow screens (< 400), use ~25% of width
          // On wider screens, cap at 120px
          final availableWidth = constraints.maxWidth;
          final chartWidth = availableWidth < 400
              ? (availableWidth * 0.25).clamp(60.0, 120.0)
              : (availableWidth * 0.20).clamp(80.0, 120.0);
          final titleStyle = Theme.of(context).textTheme.titleMedium;

          // The chevron takes a column of its own at the card's end, centred
          // on the whole card, so every line ends at one edge (#4639).
          return Padding(
            padding: const EdgeInsets.all(kRecordCardDetailedPadding),
            child: RecordListChevronRow(
              chevronColor: secondaryTextColor,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top row: avatar/checkbox, text info, chart
                  Row(
                    children: [
                      // Dive number badge, with the selection checkbox ahead
                      // of it in selection mode (never in place of it).
                      SelectionLeading(
                        isSelectionMode: isSelectionMode,
                        isChecked: isChecked,
                        onChanged: (_) => onTap?.call(),
                        child: SizedBox(
                          width: 40,
                          height: 40,
                          child: CircleAvatar(
                            backgroundColor: colorScheme.primaryContainer,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                // A planned dive holds no number, and the list
                                // passes its position as a fallback, so the
                                // badge would show a number that belongs to
                                // another dive (issue #2002).
                                child: unfilledState != null
                                    ? Icon(
                                        unfilledDiveIcon(unfilledState),
                                        size: 18,
                                        color: colorScheme.onPrimaryContainer,
                                      )
                                    : Text(
                                        '#$diveNumber',
                                        maxLines: 1,
                                        style: TextStyle(
                                          color: colorScheme.onPrimaryContainer,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                        ),
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      // Main text content (site, location, date)
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Site name with favorite and rating
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    buildTitleText(),
                                    // Same ink-centering fix as DiveModeBadge
                                    // and the header's rating number, but
                                    // without shrinking the space this line
                                    // occupies: strutStyle pins the reserved
                                    // line height to titleMedium's own natural
                                    // value (so the date line below doesn't
                                    // shift up) while textHeightBehavior only
                                    // repositions the ink within that space.
                                    // No ellipsis: a long title wraps, like the
                                    // trip and equipment cards, so the full
                                    // name is always visible.
                                    style: titleStyle
                                        ?.copyWith(
                                          fontWeight: FontWeight.w600,
                                          color: primaryTextColor,
                                        )
                                        .inkCentered,
                                    textHeightBehavior:
                                        inkCenteredTextHeightBehavior,
                                    strutStyle: titleStyle?.preservingStrut,
                                  ),
                                ),
                                // A plan or draft awaiting its computer data
                                // (issues #2002 and #637).
                                if (chipState != null) ...[
                                  const SizedBox(width: 6),
                                  UnfilledDiveChip(state: chipState),
                                ],
                                if (isFavorite) ...[
                                  const SizedBox(width: 4),
                                  const ExcludeSemantics(
                                    child: Icon(
                                      Icons.favorite,
                                      size: 18,
                                      color: AppColors.favorite,
                                    ),
                                  ),
                                ],
                                // Statistics exclusion (#526 / #1272). Explains
                                // why this dive is missing from the totals
                                // without the diver having to open it.
                                if (summary?.excludedFromStats == true ||
                                    summary?.excludedFromGasStats == true) ...[
                                  const SizedBox(width: 6),
                                  Tooltip(
                                    key: const Key('dive-excluded-badge'),
                                    message: summary!.excludedFromStats
                                        ? context
                                              .l10n
                                              .diveLog_badge_excludedFromStats
                                        : context
                                              .l10n
                                              .diveLog_badge_excludedFromGasStats,
                                    child: Icon(
                                      summary!.excludedFromStats
                                          ? Icons.bar_chart_outlined
                                          : Icons.local_gas_station_outlined,
                                      size: 16,
                                      color: colorScheme.outline,
                                    ),
                                  ),
                                ],
                                if ((summary?.safetyFindingCount ?? 0) > 0 &&
                                    ref.watch(safetyReviewEnabledProvider)) ...[
                                  const SizedBox(width: 6),
                                  SafetyFindingBadge(
                                    count: summary!.safetyFindingCount,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ],
                                if (rating != null) ...[
                                  const SizedBox(width: 8),
                                  ExcludeSemantics(
                                    child: Icon(
                                      Icons.star,
                                      size: 16,
                                      color: Colors.amber.shade600,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Text(
                                    '$rating',
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          fontWeight: FontWeight.w500,
                                          color: primaryTextColor,
                                        ),
                                  ),
                                ],
                              ],
                            ),
                            // The site, under a named dive's name.
                            if (namedTitle?.site case final site?) ...[
                              const SizedBox(height: Spacing.s2),
                              Text(
                                site,
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(color: secondaryTextColor),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                            // Site location (country/region)
                            if (siteLocation != null &&
                                siteLocation!.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              LocationWithFlag(
                                section: FlagSection.dives,
                                country: siteCountry,
                                countryCode: siteCountryCode,
                                text: Text(
                                  siteLocation!,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(color: secondaryTextColor),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                            const SizedBox(height: 4),
                            // Date/subtitle line (configurable via 'date' slot)
                            Text(
                              buildDateText(),
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(color: secondaryTextColor),
                            ),
                          ],
                        ),
                      ),
                      // Dive profile mini chart (right side)
                      if (profile.isNotEmpty)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 8),
                          child: SizedBox(
                            width: chartWidth,
                            height: 50,
                            // Marks the profile cursor scrubbed in the
                            // detail charts (#5223).
                            child: DiveListMiniProfile(
                              diveId: diveId,
                              profile: profile,
                              height: 50,
                              color: accentColor,
                            ),
                          ),
                        )
                      else if (estimate != null)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 8),
                          child: SizedBox(
                            width: chartWidth,
                            height: 50,
                            child: EstimatedProfileMiniChart(
                              profile: estimate,
                              height: 50,
                              color: accentColor,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  // Stat row plus the dive-type badges and the dive mode badge,
                  // right-aligned on the same line with the mode last.
                  // DiveCardStatRow reserves the badges' narrowest width first
                  // (types collapsed to "+N", mode at full width), so at a narrow
                  // pane the stats ellipsize instead of overflowing. Tags get
                  // their own line below.
                  SelectionInset(
                    isSelectionMode: isSelectionMode,
                    start: 52,
                    child: DiveCardStatRow(
                      stats: [
                        for (final field in [stat1Field, stat2Field])
                          _buildStat(
                            field,
                            summary,
                            units,
                            roleRanks,
                            context,
                            accentColor,
                            secondaryTextColor,
                          ),
                      ],
                      diveTypeLabels: diveTypeLabels,
                      diveMode: summary?.diveMode ?? DiveMode.oc,
                    ),
                  ),
                  // Tags, on their own line so a long tag name never competes
                  // with the stat row or the type badges for width (each chip
                  // is itself capped with an ellipsis as a defensive backstop).
                  if (tags.isNotEmpty && detailedConfig.showTags) ...[
                    const SizedBox(height: 4),
                    SelectionInset(
                      isSelectionMode: isSelectionMode,
                      start: 52,
                      child: TagChips(tags: tags, maxTags: 3),
                    ),
                  ],
                  // Extra configurable fields area
                  if (extraFields.isNotEmpty &&
                      (fullDive != null || summary != null)) ...[
                    const SizedBox(height: 4),
                    SelectionInset(
                      isSelectionMode: isSelectionMode,
                      start: 52,
                      child: LayoutBuilder(
                        builder: (context, innerConstraints) {
                          final useOneColumn = innerConstraints.maxWidth < 250;
                          return Wrap(
                            spacing: 16,
                            runSpacing: 4,
                            children: extraFields.map((field) {
                              final value = _slotValue(
                                field,
                                summary,
                                units,
                                roleRanks,
                                context.l10n,
                              );
                              final formatted = field.formatValue(value, units);
                              return SizedBox(
                                width: useOneColumn
                                    ? innerConstraints.maxWidth
                                    : (innerConstraints.maxWidth - 16) / 2,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '${field.localizedShortLabel(context.l10n)}: ',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: secondaryTextColor,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    Flexible(
                                      child: Text(
                                        formatted,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: primaryTextColor,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }).toList(),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      );
    }

    // The map layer, when the card shows one: a cached static tile under a
    // gradient that keeps the text readable.
    Widget withMapBackground(Widget content) {
      final tileUrl = _tileUrl(
        siteLatitude!,
        siteLongitude!,
        13,
        ref.watch(settingsProvider.select((s) => s.mapStyle)),
      );
      return Stack(
        children: [
          // Static map tile background (cached)
          Positioned.fill(
            child: CachedNetworkImage(
              imageUrl: tileUrl,
              httpHeaders: const {
                'User-Agent': 'Submersion Dive Log App (app.submersion)',
              },
              fit: BoxFit.cover,
              fadeInDuration: Duration.zero,
              placeholder: (_, _) => Container(color: const Color(0xFF1A1A2E)),
              errorWidget: (_, _, _) =>
                  Container(color: const Color(0xFF1A1A2E)),
            ),
          ),
          // Gradient overlay for text readability
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.3, 0.7, 1.0],
                  colors: [
                    Colors.black.withValues(alpha: 0.4),
                    Colors.black.withValues(alpha: 0.5),
                    Colors.black.withValues(alpha: 0.7),
                    Colors.black.withValues(alpha: 0.85),
                  ],
                ),
              ),
            ),
          ),
          // Content layer
          content,
        ],
      );
    }

    // A tap highlights the dive in the same frame its ink splash starts, and
    // the highlight drops the map for the selection fill. EntityListItem
    // keeps everything down to its InkWell unchanged across that (issue
    // #3474); what differs between the looks sits in the child. The
    // highlight is the fill, not an edge stripe; the key only marks the row
    // for tests.
    return EntityListItem(
      padding: EdgeInsets.zero,
      margin: margin,
      color: cardColor,
      clipBehavior: (shouldShowMap || shouldShowPhoto) ? Clip.antiAlias : null,
      semanticsLabel: diveTileSemanticsLabel(
        context,
        unfilledState,
        diveNumber,
        siteName,
        diveName: namedTitle?.name,
      ),
      // The open dive, as the other lists' rows announce theirs.
      selected: isHighlighted,
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      child: Container(
        key: isHighlighted ? const ValueKey('dive_row_highlight') : null,
        child: shouldShowPhoto
            ? DiveCardPhotoBackground(photo: cardPhoto, child: buildContent())
            : shouldShowMap
            ? withMapBackground(buildContent())
            : buildContent(),
      ),
    );
  }

  DiveCardStat _buildStat(
    DiveField field,
    DiveSummary? summary,
    UnitFormatter units,
    Map<String, int> roleRanks,
    BuildContext context,
    Color accentColor,
    Color secondaryTextColor,
  ) {
    final value = _slotValue(field, summary, units, roleRanks, context.l10n);
    final formatted = field.formatValue(value, units);
    final color = value != null ? accentColor : secondaryTextColor;
    final icon = field.icon;

    return DiveCardStat(
      icon: icon,
      text: icon != null
          ? formatted
          : '${field.localizedShortLabel(context.l10n)}: $formatted',
      color: color,
    );
  }

  /// The value of [field] for a stat slot or an extra field.
  ///
  /// Uses the full Dive when available (it has all fields), otherwise the
  /// summary. The constructor params stand in only with neither: [duration]
  /// is either of runtime and bottom time, so it would fill one slot with the
  /// other (issue #3304). [roleRanks] lists a Buddy or Dive Master field's
  /// people in the diver's role order (issue #5938).
  dynamic _slotValue(
    DiveField field,
    DiveSummary? summary,
    UnitFormatter units,
    Map<String, int> roleRanks,
    AppLocalizations l10n,
  ) {
    if (fullDive case final dive?) {
      return field.extractFromDive(
        dive,
        gasModel: units.settings.gasModel,
        diveTypeLabel: diveTypeLabelResolver,
        l10n: l10n,
        roleRanks: roleRanks,
      );
    }
    if (summary == null) return _fallbackValue(field);
    return field.extractFromSummary(
      summary,
      diveTypeLabel: diveTypeLabelResolver,
    );
  }

  /// Returns the value from the tile's constructor params for known fields.
  dynamic _fallbackValue(DiveField field) {
    return switch (field) {
      DiveField.maxDepth => maxDepth,
      DiveField.bottomTime => duration,
      DiveField.runtime => duration,
      DiveField.waterTemp => waterTemp,
      DiveField.ratingStars => rating,
      DiveField.isFavorite => isFavorite,
      DiveField.siteName => siteName,
      DiveField.siteLocation => siteLocation,
      DiveField.dateTime => dateTime,
      _ => null,
    };
  }
}
