import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/festive/festive_calendar.dart';
import 'package:submersion/shared/widgets/festive/festive_note.dart';
import 'package:submersion/core/app/app_exit_guard.dart';
import 'package:submersion/features/rules/presentation/run_rules_flow.dart';
import 'package:submersion/features/rules/domain/rule_subject.dart';
import 'package:submersion/core/router/section_navigation.dart';
import 'package:submersion/core/router/pushed_route.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_dive_stat_line.dart';
import 'package:submersion/features/dive_log/presentation/widgets/deco_analysis_progress.dart';
import 'package:submersion/features/dive_log/presentation/widgets/search/dive_search_action.dart';
import 'package:submersion/core/services/export/csv/codec/csv_export_units.dart';
import 'package:submersion/core/services/export/uddf/uddf_dives_extras.dart';
import 'package:submersion/core/services/export/uddf/uddf_source_fetch.dart';

import 'package:submersion/core/constants/card_color.dart';
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/constants/sort_options_display.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/export/pdf/diver_photo_loader.dart';
import 'package:submersion/core/services/pdf_templates/pdf_date_formatter.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/dive_log/presentation/helpers/refresh_after_combine.dart';
import 'package:submersion/features/dive_log/data/services/dive_bulk_delete_service.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/divers/presentation/widgets/misplaced_logbook_banner.dart';
import 'package:submersion/core/constants/pdf_templates.dart';
import 'package:submersion/features/transfer/presentation/widgets/pdf_export_dialog.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/providers/highlight_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/view_config_providers.dart';
import 'package:submersion/features/dive_log/presentation/helpers/dive_list_sections.dart';
import 'package:submersion/features/dive_log/presentation/providers/trip_group_collapse_provider.dart';
import 'package:submersion/features/dive_log/presentation/helpers/dive_list_nav_stops.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_item.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_scrubber.dart';
import 'package:submersion/features/dive_log/presentation/widgets/trip_group_header.dart';
import 'package:submersion/features/species_id/presentation/providers/species_batch_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/find_species_batch_flow.dart';
import 'package:submersion/features/trips/presentation/helpers/new_trip_from_selection.dart';
import 'package:submersion/features/dive_log/presentation/widgets/bulk_primary_source_action.dart';
import 'package:submersion/features/weather/presentation/widgets/fetch_conditions_bulk_action.dart';
import 'package:submersion/features/weather/presentation/widgets/fetch_conditions_menu_item.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/widgets/export_destination_sheet.dart';
import 'package:submersion/shared/widgets/list_view_mode_toggle.dart';
import 'package:submersion/shared/widgets/logbook_menu.dart';
import 'package:submersion/shared/widgets/master_detail/keyboard_list_navigator.dart';
import 'package:submersion/shared/widgets/master_detail/list_position_restorer.dart';
import 'package:submersion/shared/widgets/master_detail/map_view_toggle_button.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_form_scope.dart';
import 'package:submersion/shared/widgets/master_detail/remembered_selection.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/shared/widgets/sort_bottom_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/csv_unit_mode_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/export_providers.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_type_label_resolver.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_prefill.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/data_quality/presentation/providers/data_quality_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_computer/presentation/helpers/reparse_selected_dives.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/features/dive_log/presentation/widgets/add_dive_bottom_sheet.dart';
import 'package:submersion/features/dive_log/presentation/widgets/combine_dives_dialog.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_numbering_dialog.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_table_view.dart';
import 'package:submersion/features/dive_log/presentation/widgets/search/close_dive_search.dart';
import 'package:submersion/features/dive_log/presentation/widgets/search/dive_search_header.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/bulk_action.dart';
import 'package:submersion/shared/selection/select_items_menu_entries.dart';
import 'package:submersion/shared/selection/selectable_list_scope.dart';
import 'package:submersion/shared/selection/selection_app_bar.dart';
import 'package:submersion/shared/selection/selection_controller.dart';
import 'package:submersion/shared/selection/selection_state.dart';
import 'package:submersion/shared/widgets/app_date_picker.dart';
import 'package:submersion/shared/widgets/feature_accent.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_list_count_providers.dart';
import 'package:submersion/shared/models/subtitle_text.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/settings/presentation/providers/list_arrangement_writes.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_arrangement_provider.dart';
import 'package:submersion/features/equipment/domain/models/equipment_arrangement.dart';

/// True if [d]'s date falls within [r], inclusive of the end calendar day.
bool inDateRange(DiveSummary d, DateTimeRange r) {
  final day = DateTime(d.dateTime.year, d.dateTime.month, d.dateTime.day);
  final start = DateTime(r.start.year, r.start.month, r.start.day);
  final end = DateTime(r.end.year, r.end.month, r.end.day);
  return !day.isBefore(start) && !day.isAfter(end);
}

/// Formats offered by the bulk export sheet.
enum _BulkExportFormat { pdf, csv, uddf }

/// Content widget for the dive list, used in master-detail layout.
///
/// This widget contains the core list functionality extracted from DiveListPage.
/// It can be used standalone (mobile) or as the master pane in a split view (desktop).
/// Height of the grouping-paused notice row, when it is showing.
///
/// This must equal what the notice actually renders at: 8px of top padding
/// over a Row whose height comes from the action button's 48px tap target.
/// [_scrollToSelectedItem] subtracts it from the scrollable to work out how
/// much of that height is dive rows, so a value that drifted from the real
/// one would bias every scroll-to-selected estimate by the difference,
/// silently, and only while the notice happens to be showing.
///
/// Deliberately NOT enforced by wrapping the notice in a SizedBox of this
/// height: that makes any test comparing the two a tautology, and would hide
/// a content change by clipping it rather than failing.
/// `dive_list_grouping_paused_test.dart` measures the real widget against it.
const double kGroupingPausedNoticeHeight = 56;

/// Trailing spacer that keeps the last row clear of the FAB.
const double _kListBottomSpacer = 80;

/// How far ahead of the end of the loaded rows the next page is asked for,
/// in viewport heights.
///
/// A fling crosses a viewport in a few frames. The old margin of 200 px, about
/// one card, let a fast scroll reach the end of the loaded rows and stop dead
/// while the page query ran (#3506). Three viewports give the query that long
/// to land before the scroll gets there.
const double _kPrefetchViewports = 3;

/// Below this width, Sort folds into the overflow menu instead of sitting
/// as its own app bar icon (#3076): four icons (map, search, sort, overflow)
/// otherwise squeeze the title down to a few characters. Comfortably above
/// the fixed master-detail pane (440dp, see kRefinePanelSideWidth's sibling
/// constant in MasterDetailScaffold) once its own padding is subtracted, so
/// that pane always folds; narrow phones fold too, wide hosts do not.
const double _kFoldSortWidth = 480;

/// Below this the app bar has no room for a festival's mark beside a long
/// title, so the mark goes into the overflow menu. A back button takes its
/// width on top.
const double _kFoldFestiveMarkWidth = 400;

final _log = LoggerService.forClass(DiveListContent);

class DiveListContent extends ConsumerStatefulWidget {
  /// Callback when an item is selected. Used in master-detail mode.
  final void Function(String?)? onItemSelected;

  /// Currently selected item ID. Used to highlight the selected item.
  final String? selectedId;

  /// Whether to show the app bar. Set to false when used inside MasterDetailScaffold.
  final bool showAppBar;

  /// Whether the compact header (shown when [showAppBar] is false) leads with
  /// a back arrow. Set by a dive list pushed over the page that opened it
  /// (#3292); a page that merely embeds the list owns its own way back.
  final bool showBackButton;

  /// Optional floating action button to display when showAppBar is true.
  final Widget? floatingActionButton;

  /// Callback for when an item is tapped in map mode.
  /// When provided along with [isMapMode], this will be called instead of
  /// navigating to the detail page.
  final void Function(DiveSummary dive)? onItemTapForMap;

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

  const DiveListContent({
    super.key,
    this.onItemSelected,
    this.selectedId,
    this.showAppBar = true,
    this.showBackButton = false,
    this.floatingActionButton,
    this.onItemTapForMap,
    this.isMapMode = false,
    this.isMapViewActive = false,
    this.onMapViewToggle,
    this.selectionController,
  });

  @override
  ConsumerState<DiveListContent> createState() => _DiveListContentState();
}

class _DiveListContentState extends ConsumerState<DiveListContent> {
  /// How many optional compact stats the rows show, the same on each. Those
  /// beyond are hidden, and loading every dive for them would be wasted
  /// (issue #6240).
  int _optionalStatsShown = 0;

  bool _onOptionalStatsShown(CompactOptionalStatsShown notification) {
    if (notification.count != _optionalStatsShown) {
      setState(() => _optionalStatsShown = notification.count);
    }
    return true;
  }

  /// Moved when opening a row was refused (issue #4527), so the keyboard
  /// cursor goes back to the dive that stayed open.
  final _refusedOpen = ValueNotifier<int>(0);

  /// The bulk-selection state machine for this list: the page's when it
  /// passes one, otherwise this list's own.
  ///
  /// Replaces the hand-rolled `_isSelectionMode` / `_selectedIds` /
  /// `_anchorId` trio, so entry, exit, ranges and pruning follow the same
  /// rules as every other selectable surface.
  late final SelectionController _selection = _adoptSelection();

  /// Only a controller this list created is this list's to dispose. Set in
  /// the same step that picks the controller, so the two cannot disagree.
  bool _ownsSelection = false;

  SelectionController _adoptSelection() {
    final external = widget.selectionController;
    _ownsSelection = external == null;
    return external ?? SelectionController();
  }

  DeletedDives? _deletedDives;
  DiveMergeOutcome? _lastMergeOutcome;
  final ScrollController _scrollController = ScrollController();
  String? _lastScrolledToId;

  /// On the list's scrubber, which sits inside the keyboard navigator: a
  /// jump to a typed dive number, or any scroll to a dive, lands on the
  /// dive's row through it, after the frame.
  final GlobalKey _listBodyKey = GlobalKey();

  /// Counts jumps to a typed dive number, so only the latest one lands; a
  /// scroll by the diver counts too, dropping a landing still pending.
  int _numberJumps = 0;

  /// Counts jumps to a typed dive number alone, so only the latest one
  /// opens its dive where that waits on the landing.
  int _jumpRequests = 0;

  /// Brings the list back to the dive last opened when it is built again
  /// after the diver left it (#3301).
  late final ListPositionRestorer _positionRestorer = ListPositionRestorer(
    controller: _scrollController,
    attempt: _restoreRememberedDive,
  );

  /// The sections the list rendered on its last build.
  ///
  /// Read only by [_scrollToSelectedItem], which has to know how much of the
  /// scrollable height is trip-group chrome rather than dive rows, and which
  /// dives are folded away and so occupy none of it (#1193).
  List<DiveListSection> _lastSections = const [];

  /// Whether the last build showed the grouping-paused notice, which sits
  /// above every row and shifts them all down.
  bool _lastShowedPausedNotice = false;

  /// Guards the retry to a single attempt, so a target that stays invisible
  /// cannot ping-pong between build and post-frame forever.
  String? _scrollRetriedFor;

  /// True while a kick from the loader row is waiting for the frame to end.
  ///
  /// Several builds can ask before the callback runs, since a scroll pass
  /// rebuilds the row each time it re-enters the viewport. One pending kick is
  /// enough.
  bool _autoLoadKickScheduled = false;

  /// End's loads of the dives past the end of the list still running, which
  /// the scrubber shows as it does its own loads (#3302). A count, so a
  /// second End does not lose the panel when the first load lands.
  int _restLoads = 0;
  bool _selectionFromList =
      false; // Track if selection originated from list tap

  /// Convenience mirrors of the controller, so the widget tree reads clearly.
  bool get _isSelectionMode => _selection.value.isActive;
  Set<String> get _selectedIds => _selection.value.checkedIds;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    // Each page that lands is a change, even while the dive is still being
    // looked for, so the restorer keeps paging until it is found. The table
    // shows every dive and scrolls to its own highlighted row, and does not
    // use the paged list at all; a view-mode switch builds a new list.
    if (ref.read(diveListViewModeProvider) != ListViewMode.table) {
      _positionRestorer.start(ref, paginatedDiveListProvider);
    }
    // If there's already a selected ID on init (e.g., from URL), scroll to it after build
    if (widget.selectedId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollToSelectedItem();
      });
    }
    // Initialize profile panel visibility from persisted setting
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final settings = ref.read(settingsProvider);
      ref.read(showProfilePanelProvider.notifier).state =
          settings.showProfilePanelInTableView;
    });
  }

  @override
  void dispose() {
    _refusedOpen.dispose();
    _positionRestorer.dispose();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    if (_ownsSelection) _selection.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    // The diver comes first: a jump to a typed number still loading drops
    // its landing rather than pulling the list from where they put it.
    if (_scrollController.positions.any(isScrolledByDiver)) _numberJumps++;
    // Once a page load has failed, only the Retry button asks again, matching
    // [_loadNextPageIfStranded]. Sitting at the bottom of the list produces a
    // scroll notification on every settle and overscroll bounce, so retrying
    // from here would swap the retry row back for a spinner under the diver's
    // thumb again and again, and put a failing query behind each one.
    final paginated = ref.read(paginatedDiveListProvider).value;
    if (paginated?.loadMoreFailed ?? false) return;
    if (_isNearLoadedEnd) {
      ref.read(paginatedDiveListProvider.notifier).loadNextPage();
    }
  }

  /// Whether the end of the loaded rows is within [_kPrefetchViewports] of
  /// the bottom of the viewport.
  bool get _isNearLoadedEnd {
    if (!_scrollController.hasClients) return false;
    final position = _scrollController.position;
    if (!position.hasContentDimensions || !position.hasViewportDimension) {
      return false;
    }
    return position.maxScrollExtent - position.pixels <=
        position.viewportDimension * _kPrefetchViewports;
  }

  /// Load the next page when the trailing loader row is built with nothing in
  /// flight to resolve it and the end of the loaded rows is near.
  ///
  /// [_onScroll] only fires on scroll activity, and when the list shrinks under
  /// a position that is already at the bottom -- a reload, a bulk delete --
  /// Flutter clamps the offset during layout without notifying scroll
  /// listeners. The spinner then sits there until the diver scrolls by hand
  /// (#1610). So every build of the row checks, once the frame is laid out,
  /// whether the end is within reach.
  ///
  /// Building the row is not by itself a sign that it is on screen: it sits in
  /// a [SliverToBoxAdapter], which builds its child however far below the
  /// viewport it is. Kicking on the build alone made each appended page ask
  /// for the next, so the whole log streamed in page after page from the
  /// moment the list opened, every page a hitch under a fast scroll (#3506).
  ///
  /// A page load that failed is left alone: the row shows a retry affordance
  /// instead of a spinner, so there is nothing stranded to rescue. [_onScroll]
  /// bows out of a failed state for the same reason, so the Retry button is
  /// the only way back.
  ///
  /// This cannot become a retry storm. A kick flips `isLoadingMore` on the
  /// spot, a load that fails raises `loadMoreFailed`, and a load with nothing
  /// left to fetch drops `hasMore`, so every outcome closes the door behind it.
  /// Deliberately no "already kicked at this row count" guard: the count comes
  /// back to a value it has held before whenever the list shrinks -- a bulk
  /// delete, a narrower reload -- and remembering it would decline the kick
  /// exactly when the row is stranded again.
  void _loadNextPageIfStranded(PaginatedDiveListState paginatedState) {
    if (!paginatedState.hasMore || paginatedState.isLoadingMore) return;
    if (paginatedState.loadMoreFailed || _autoLoadKickScheduled) return;
    _autoLoadKickScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _autoLoadKickScheduled = false;
      if (!mounted) return;
      // Re-read rather than trusting the state this was scheduled from. A load
      // can start and fail between that build and the end of the frame, and
      // this kick must not be the thing that clears loadMoreFailed and retries
      // behind the diver's back -- after a failure the Retry button is the
      // only way back.
      final latest = ref.read(paginatedDiveListProvider).value;
      if (latest == null || !latest.hasMore) return;
      if (latest.isLoadingMore || latest.loadMoreFailed) return;
      if (!_isNearLoadedEnd) return;
      ref.read(paginatedDiveListProvider.notifier).loadNextPage();
    });
  }

  /// [state] with `isLoadingMore` cleared, so that flag alone never counts as
  /// a change to the list body.
  static AsyncValue<PaginatedDiveListState> _withoutLoadingFlag(
    AsyncValue<PaginatedDiveListState> state,
  ) {
    if (state case AsyncData(:final value) when value.isLoadingMore) {
      return AsyncData(value.copyWith(isLoadingMore: false));
    }
    return state;
  }

  @override
  void didUpdateWidget(DiveListContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    // When selectedId changes and it's a new selection from outside the list, scroll to it
    if (widget.selectedId != null &&
        widget.selectedId != oldWidget.selectedId &&
        widget.selectedId != _lastScrolledToId) {
      // Skip scrolling if the selection came from tapping within the list
      if (_selectionFromList) {
        _selectionFromList = false;
        _lastScrolledToId = widget.selectedId;
      } else {
        _scrollToSelectedItem();
      }
    }
  }

  /// Scroll the list to show [overrideId], or the current [widget.selectedId]
  /// when omitted. An explicit id lets callers (e.g. the combine flow) scroll
  /// to a freshly created row without depending on when the URL selection
  /// propagates.
  /// Rebuilds so the target's trip opens, then retries the scroll once.
  ///
  /// Bounded to a single attempt per target: a dive that is still not visible
  /// after its trip is forced open is not going to become visible by trying
  /// again, and an unbounded retry would spin build-to-frame forever.
  void _retryScrollOnceAfterExpand(
    String targetId,
    List<DiveSummary> dives, {
    bool jump = false,
  }) {
    if (!shouldRetryScrollAfterExpanding(
      targetId: targetId,
      loadedDives: dives,
      visibleDives: visibleDivesOf(_lastSections),
      alreadyRetriedFor: _scrollRetriedFor,
    )) {
      return;
    }

    _scrollRetriedFor = targetId;
    // A real expansion, not a render-time override. An override would have to
    // stay set for the trip to remain open, which silently defeated the
    // header's own collapse control; clearing it instead would re-hide the
    // dive the scroll just travelled to.
    final tripId = dives.firstWhere((d) => d.id == targetId).tripId;
    if (tripId != null) {
      ref.read(collapsedTripIdsProvider.notifier).expand(tripId);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollToSelectedItem(targetId, jump);
      // That call measures inside a post-frame callback of its own, and a
      // callback only runs when some frame is scheduled. By here the tree has
      // settled and nothing else would schedule one, so the retry would sit
      // registered and never fire.
      WidgetsBinding.instance.scheduleFrame();
    });
  }

  /// How many pinned trip headers sit above [diveId] in the current layout.
  ///
  /// A header before the target adds its own extent to the target's offset,
  /// which a flat average over dive rows cannot account for.
  int _headerCountBefore(String diveId) {
    var headers = 0;
    for (final section in _lastSections) {
      if (section is TripSection) {
        headers++;
        if (!section.collapsed &&
            section.entries.any((e) => e.dive.id == diveId)) {
          return headers;
        }
      } else if (section.entries.any((e) => e.dive.id == diveId)) {
        return headers;
      }
    }
    return headers;
  }

  /// Loads every dive past the end of the list, so End lands on the last
  /// dive rather than the last loaded one (#3302), and Select All and Select
  /// by date range reach every dive the filter matches (#5022).
  ///
  /// Reports whether no read failed: a failed one leaves the list flagged
  /// for retry with dives still missing.
  Future<bool> _loadRestOfList() async {
    final paginated = ref.read(paginatedDiveListProvider).value;
    if (paginated == null || !paginated.hasMore) return true;
    setState(() => _restLoads++);
    try {
      // A failed read is logged and flagged for retry by the notifier; this
      // catches anything else.
      await ref.read(paginatedDiveListProvider.notifier).loadRest();
      return !(ref.read(paginatedDiveListProvider).value?.loadMoreFailed ??
          false);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to load the rest of the dive list',
        error: e,
        stackTrace: stackTrace,
      );
      return false;
    } finally {
      if (mounted) setState(() => _restLoads--);
    }
  }

  /// Every dive the filter matches, once the ones past the loaded pages are
  /// in, or null when a read failed: a bulk action given only the dives that
  /// loaded would miss the rest without anyone seeing, so the caller checks
  /// nothing new and the diver is told to try again.
  ///
  /// A filter or sort changed meanwhile reloads the list from the top, and
  /// the read can land while that reload has no rows yet: checking "all" of
  /// none would clear the diver's checks, so the dives held when this started
  /// answer instead, and the prune drops them once the new rows land.
  Future<List<DiveSummary>?> _loadAllDives() async {
    final before = ref.read(paginatedDiveListProvider).value?.dives ?? const [];
    // Read before the await: the list can be gone once the rows are in.
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failedMessage = context.l10n.common_selection_selectAllLoadFailed;
    final loaded = await _loadRestOfList();
    if (!loaded) {
      messenger?.showSnackBar(SnackBar(content: Text(failedMessage)));
      return null;
    }
    if (!mounted) return before;
    return ref.read(paginatedDiveListProvider).value?.dives ?? before;
  }

  Future<List<String>?> _loadAllDiveIds() async {
    final dives = await _loadAllDives();
    return dives == null ? null : [for (final dive in dives) dive.id];
  }

  void _landOnDive(BuildContext context, String diveId, {required bool toTop}) {
    for (final (index, section) in _lastSections.indexed) {
      if (!section.entries.any((e) => e.dive.id == diveId)) continue;
      final key = section is TripSection && section.collapsed
          ? diveListTripHeaderKey(index, section.tripId)
          : diveId;
      if (toTop) {
        KeyboardListNavigator.revealRow(context, key);
      } else {
        KeyboardListNavigator.keepRowVisible(context, key);
      }
      return;
    }
  }

  /// One try at bringing the list back to [rememberedDiveIdProvider]'s dive,
  /// for [_positionRestorer]: true once there is nothing left to wait for.
  ///
  /// A dive beyond the loaded rows pages the list forward; the restorer tries
  /// again as each page lands. A selection already in the address (a deep
  /// link) is scrolled to by [initState] instead, and a list pushed over
  /// another page (a site's dives) starts at its top.
  bool _restoreRememberedDive() {
    if (!mounted) return true;
    if (widget.selectedId != null || isImperativelyPushed(context)) return true;
    final remembered = ref.read(rememberedDiveIdProvider);
    if (remembered case AsyncData(:final value)) {
      if (value != null) {
        // Not laid out yet: try again once the list is on screen.
        if (!_scrollController.hasClients) return false;
        // Claimed now, so the selection the detail pane restores to the same
        // dive does not animate the list a second time.
        _lastScrolledToId = value;
        _scrollToSelectedItem(value, true);
      }
      return true;
    }
    final paged = ref.read(paginatedDiveListProvider).value;
    if (paged != null && !paged.isLoadingMore) {
      ref.read(paginatedDiveListProvider.notifier).loadNextPage();
    }
    return false;
  }

  /// [jump] moves straight to the dive rather than animating there, for a
  /// list being restored, which should not visibly travel from the top.
  void _scrollToSelectedItem([String? overrideId, bool jump = false]) {
    final targetId = overrideId ?? widget.selectedId;
    if (targetId == null) return;

    // Get the current dive list from the paginated provider
    final divesAsync = ref.read(paginatedDiveListProvider);
    divesAsync.whenData((paginatedState) {
      final dives = paginatedState.dives;
      final index = dives.indexWhere((d) => d.id == targetId);
      if (index >= 0 && _scrollController.hasClients) {
        // Use post-frame callback to ensure layout is complete
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!_scrollController.hasClients || dives.isEmpty) return;

          final maxScroll = _scrollController.position.maxScrollExtent;
          final viewportHeight = _scrollController.position.viewportDimension;

          // Rows are built lazily, so there is no exact offset to read; this
          // estimates one from scroll geometry. With trip grouping the
          // scrollable also carries chrome that is not a dive row (a pinned
          // header per group, the paused notice, the bottom spacer), and a
          // dive folded inside a collapsed trip occupies no height at all.
          // Averaging raw height over every loaded dive would count that
          // chrome as dive rows and count hidden dives as if they were
          // visible, landing the scroll well off target (#1193).
          final visible = visibleDivesOf(_lastSections);
          final visibleIndex = visible.indexWhere((d) => d.id == targetId);
          if (visibleIndex < 0 || visible.isEmpty) {
            // Loaded, but folded inside a collapsed trip as of the build this
            // callback is measuring. Open that trip and retry once on the far
            // side of the rebuild. Without the retry the scroll gives up
            // silently and the dive is left off screen, most visibly on the
            // merge path, whose target arrives as an override and so never
            // reaches widget.selectedId.
            _retryScrollOnceAfterExpand(targetId, dives, jump: jump);
            return;
          }

          final headerExtent = tripGroupHeaderExtent(context);
          final headerCount = _lastSections.whereType<TripSection>().length;
          final noticeHeight = _lastShowedPausedNotice
              ? kGroupingPausedNoticeHeight
              : 0.0;
          final chromeHeight =
              headerCount * headerExtent + noticeHeight + _kListBottomSpacer;

          // Whatever is left is dive rows, spread over the visible ones.
          final rowsHeight = maxScroll + viewportHeight - chromeHeight;
          final avgItemHeight = rowsHeight <= 0
              ? 0.0
              : rowsHeight / visible.length;

          // Headers above the target push it further down the scrollable.
          final headersBefore = _headerCountBefore(targetId);

          final targetOffset =
              noticeHeight +
              headersBefore * headerExtent +
              visibleIndex * avgItemHeight -
              (viewportHeight / 3);
          final clampedOffset = targetOffset.clamp(0.0, maxScroll);

          // The estimate only gets near on a log of uneven rows, landing
          // dozens of dives off on a long one (#3744). From there, show the
          // row itself, building it first if the estimate missed it; a row
          // the estimate already put in view stays where it is. Not after
          // the diver has taken the list over mid-animation, nor once a newer
          // scroll to another dive has cut this one short.
          void showRow() {
            final listContext = _listBodyKey.currentContext;
            if (!mounted || listContext == null) return;
            if (_lastScrolledToId != targetId) return;
            if (_scrollController.positions.any(isScrolledByDiver)) return;
            _landOnDive(listContext, targetId, toTop: false);
          }

          if (jump) {
            _scrollController.jumpTo(clampedOffset);
            WidgetsBinding.instance.addPostFrameCallback((_) => showRow());
            WidgetsBinding.instance.scheduleFrame();
          } else {
            _scrollController
                .animateTo(
                  clampedOffset,
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeInOut,
                )
                .then((_) => showRow());
          }
          _lastScrolledToId = targetId;
        });
        // The measuring callback needs a frame to run in, which a settled
        // list being restored would not otherwise schedule.
        WidgetsBinding.instance.scheduleFrame();
      }
    });
  }

  /// Enter selection mode implicitly, from a modifier-click, checking [id].
  ///
  /// Clearing the highlight keeps the detail pane from arguing with the bulk
  /// selection about what the row means.
  ///
  /// The Select controls route to [SelectionController.enterExplicit] directly
  /// -- they have no row to check -- so this helper only ever serves the
  /// implicit path, which since the removal of long-press entry means
  /// modifier-click alone.
  void _enterImplicitSelection(String id, {String? seedId}) {
    ref.read(highlightedDiveIdProvider.notifier).state = null;
    _selection.enterImplicit(id, seedId: seedId);
  }

  /// Cmd/Ctrl-click [id], carrying the highlighted dive into the selection.
  ///
  /// Outside selection mode the highlighted row is what the user sees as
  /// selected, so a modifier-click adds to it rather than replacing it. A
  /// highlight that filtering has pushed out of [orderedIds] is ignored, so
  /// the count can never include a dive that is not on screen.
  void _modifierTap(String id, List<String> orderedIds) {
    final highlighted = ref.read(highlightedDiveIdProvider);
    _enterImplicitSelection(
      id,
      seedId: highlighted != null && orderedIds.contains(highlighted)
          ? highlighted
          : null,
    );
  }

  void _exitSelectionMode() => _selection.exit();

  void _toggleSelection(String id) => _selection.toggle(id);

  /// Select the contiguous span from the anchor dive to [targetId].
  ///
  /// With no anchor yet, the highlighted row is the origin, matching Finder.
  void _selectRangeTo(String targetId, List<DiveSummary> dives) {
    _selection.extendTo(
      targetId,
      dives.map((d) => d.id).toList(),
      fallbackAnchorId: ref.read(highlightedDiveIdProvider),
    );
  }

  /// Pick a date range and select every dive whose date falls inside it.
  ///
  /// [loadDives] returns every dive the list shows, including any past the
  /// loaded pages, and is read only once a range is picked.
  Future<BulkActionOutcome> _selectByDateRange(
    Future<List<DiveSummary>?> Function() loadDives,
  ) async {
    final range = await showAppDateRangePicker(
      context: context,
      firstDate: DateTime(1970),
      lastDate: DateTime(2100),
    );
    if (range == null) return BulkActionOutcome.cancelled;
    final dives = await loadDives();
    if (dives == null) return BulkActionOutcome.failed;
    if (!mounted) return BulkActionOutcome.cancelled;
    final matching = dives
        .where((d) => inDateRange(d, range))
        .map((d) => d.id)
        .toList();
    _selection.selectAll([..._selectedIds, ...matching]);
    return BulkActionOutcome.completed;
  }

  Future<BulkActionOutcome> _confirmAndDelete() async {
    final count = _selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.diveLog_bulkDelete_title),
        content: Text(context.l10n.diveLog_bulkDelete_confirm(count)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(context.l10n.common_action_delete),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final scaffoldMessenger = ScaffoldMessenger.of(context);
      final idsToDelete = _selectedIds.toList();

      // If the currently selected item in master-detail is being deleted, clear it
      if (widget.selectedId != null &&
          idsToDelete.contains(widget.selectedId)) {
        widget.onItemSelected?.call(null);
      }

      _exitSelectionMode();

      final deletedDives = await ref
          .read(paginatedDiveListProvider.notifier)
          .bulkDeleteDives(idsToDelete);

      _deletedDives = deletedDives;

      if (mounted) {
        // Done, with an Undo: confirmed under the finger (issue #5715).
        if (deletedDives.dives.isNotEmpty) AppHaptics.of(context).confirm();
        scaffoldMessenger.clearSnackBars();
        scaffoldMessenger.showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.diveLog_bulkDelete_snackbar(
                deletedDives.dives.length,
              ),
            ),
            duration: const Duration(seconds: 5),
            showCloseIcon: true,
            persist: false,
            action: SnackBarAction(
              label: context.l10n.diveLog_bulkDelete_undo,
              onPressed: () async {
                if (_deletedDives != null && _deletedDives!.dives.isNotEmpty) {
                  final complete = await ref
                      .read(paginatedDiveListProvider.notifier)
                      .restoreDives(_deletedDives!);
                  _deletedDives = null;
                  if (mounted) {
                    scaffoldMessenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          complete
                              ? context.l10n.diveLog_bulkDelete_restored
                              : context
                                    .l10n
                                    .diveLog_bulkDelete_restoredIncomplete,
                        ),
                        duration: Duration(seconds: complete ? 2 : 6),
                      ),
                    );
                  }
                }
              },
            ),
          ),
        );
      }
      return BulkActionOutcome.completed;
    }
    return BulkActionOutcome.cancelled;
  }

  /// Show the combine-dives dialog for the current selection, then refresh
  /// the list/detail/stats providers and surface an undoable snackbar.
  ///
  /// Mirrors [_confirmAndDelete]'s messenger-capture and stale-detail
  /// clearing, but the snackbar action is #406-complete: `persist: false` is
  /// required whenever a SnackBar has an action, otherwise it defaults to
  /// persisting until explicitly dismissed.
  Future<BulkActionOutcome> _combineSelected() async {
    final ids = _selectedIds.toList();
    if (ids.length < 2) return BulkActionOutcome.cancelled;
    final scaffoldMessenger = ScaffoldMessenger.of(context);

    final outcome = await showCombineDivesDialog(
      context: context,
      diveIds: ids,
    );
    if (outcome == null) return BulkActionOutcome.cancelled;
    if (!mounted) return BulkActionOutcome.completed;

    // Select the merged dive the same way a list tap does: highlight its row
    // (highlightedDiveIdProvider) AND open it in the detail pane
    // (onItemSelected). Scrolling happens after the list reload settles
    // below -- didUpdateWidget's scroll fires now, before the reloaded list
    // contains the brand-new merged row, so it would find nothing.
    _exitSelectionMode();
    ref.read(highlightedDiveIdProvider.notifier).state = outcome.mergedDive.id;
    widget.onItemSelected?.call(outcome.mergedDive.id);
    _lastMergeOutcome = outcome;
    _invalidateStatsAfterMerge();

    // Captured now (synchronously, while context is still valid) so the
    // Undo action's async onPressed never has to read context.l10n after an
    // await.
    final l10n = context.l10n;

    scaffoldMessenger.clearSnackBars();
    final snackBar = scaffoldMessenger.showSnackBar(
      SnackBar(
        content: Text(l10n.diveLog_combine_snackbar(ids.length)),
        duration: const Duration(seconds: 5),
        // #406: an action defaults to persist: true; force auto-dismiss and
        // allow closing without triggering Undo.
        persist: false,
        showCloseIcon: true,
        action: SnackBarAction(
          label: l10n.diveLog_bulkDelete_undo,
          onPressed: () async {
            final toUndo = _lastMergeOutcome;
            if (toUndo == null) return;
            _lastMergeOutcome = null;
            // Single attempt: on failure the snapshot may be partially
            // applied, so it is not restored to _lastMergeOutcome for retry
            // (#449 review F4).
            try {
              await ref.read(diveMergeServiceProvider).undo(toUndo.snapshot);
              _refreshAfterMerge();
              // The originals are back and the merged dive is gone; their
              // findings, sensor summaries and metrics are rebuilt.
              refreshAfterCombine(
                originalIds: ids,
                mergedId: toUndo.mergedDive.id,
              );
              if (mounted) {
                // The merged dive no longer exists; clear it from the detail
                // pane and the row highlight if it is still selected.
                if (widget.selectedId == toUndo.mergedDive.id) {
                  widget.onItemSelected?.call(null);
                }
                if (ref.read(highlightedDiveIdProvider) ==
                    toUndo.mergedDive.id) {
                  ref.read(highlightedDiveIdProvider.notifier).state = null;
                }
                scaffoldMessenger.showSnackBar(
                  SnackBar(
                    content: Text(l10n.diveLog_combine_undone),
                    duration: const Duration(seconds: 2),
                  ),
                );
              }
            } catch (_) {
              scaffoldMessenger.showSnackBar(
                SnackBar(
                  content: Text(l10n.diveLog_combine_undoError),
                  duration: const Duration(seconds: 4),
                ),
              );
            }
          },
        ),
      ),
    );

    // Drop the retained undo snapshot once the snackbar closes without Undo
    // (timeout/dismiss), so the copied profile/child rows aren't held for the
    // widget's lifetime. Guard on identity in case another merge replaced it.
    snackBar.closed.then((reason) {
      if (reason != SnackBarClosedReason.action &&
          identical(_lastMergeOutcome, outcome)) {
        _lastMergeOutcome = null;
      }
    });

    // Reload the list and wait for it to settle -- now including the new
    // merged dive -- then scroll that row into view. The reload must finish
    // first or the row won't exist yet to scroll to.
    await ref.read(paginatedDiveListProvider.notifier).refresh();
    if (mounted) _scrollToSelectedItem(outcome.mergedDive.id);
    return BulkActionOutcome.completed;
  }

  /// Invalidate the merge-derived providers other than the paginated list
  /// (which the combine path reloads explicitly so it can scroll afterwards).
  void _invalidateStatsAfterMerge() {
    ref.invalidate(diveListNotifierProvider);
    ref.invalidate(diveStatisticsProvider);
    ref.invalidate(diveNumberingInfoProvider);
  }

  void _refreshAfterMerge() {
    ref.invalidate(paginatedDiveListProvider);
    _invalidateStatsAfterMerge();
  }

  Future<BulkActionOutcome> _showExportDialog() async {
    final count = _selectedIds.length;

    final format = await showModalBottomSheet<_BulkExportFormat>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Text(
                      context.l10n.diveLog_bulkExport_title(count),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: context.l10n.common_action_close,
                      onPressed: () => Navigator.pop(sheetContext),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.picture_as_pdf),
                title: Text(context.l10n.diveLog_bulkExport_pdf),
                subtitle: Text(context.l10n.diveLog_bulkExport_pdfDescription),
                onTap: () => Navigator.pop(sheetContext, _BulkExportFormat.pdf),
              ),
              ListTile(
                leading: const Icon(Icons.table_chart),
                title: Text(context.l10n.diveLog_bulkExport_csv),
                subtitle: Text(context.l10n.diveLog_bulkExport_csvDescription),
                onTap: () => Navigator.pop(sheetContext, _BulkExportFormat.csv),
              ),
              ListTile(
                leading: const Icon(Icons.code),
                title: Text(context.l10n.diveLog_bulkExport_uddf),
                subtitle: Text(context.l10n.diveLog_bulkExport_uddfDescription),
                onTap: () =>
                    Navigator.pop(sheetContext, _BulkExportFormat.uddf),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );

    if (format == null || !mounted) return BulkActionOutcome.cancelled;
    return _exportSelectedAs(format, switch (format) {
      _BulkExportFormat.pdf => context.l10n.diveLog_bulkExport_pdf,
      _BulkExportFormat.csv => context.l10n.diveLog_bulkExport_csv,
      _BulkExportFormat.uddf => context.l10n.diveLog_bulkExport_uddf,
    });
  }

  Future<BulkActionOutcome> _exportSelectedAs(
    _BulkExportFormat format,
    String formatLabel,
  ) async {
    // PDF gets the same template picker the Transfer page uses, so a bulk
    // export is not silently a different document from a full-logbook one.
    PdfExportOptions? pdfOptions;
    if (format == _BulkExportFormat.pdf) {
      pdfOptions = await PdfExportDialog.show(context);
      // A null return means the diver cancelled, not that anything failed.
      if (pdfOptions == null || !mounted) return BulkActionOutcome.cancelled;
    }

    // Only UDDF carries raw dive computer bytes, so only it offers the
    // toggle; every other format has nothing to include or leave out.
    final choice = await showExportDestinationSheetWithOptions(
      context,
      title: formatLabel,
      showRawDataToggle: format == _BulkExportFormat.uddf,
      showDiveContentToggles: format == _BulkExportFormat.uddf,
      showCsvUnitsToggle: format == _BulkExportFormat.csv,
      initialCsvUnitMode: ref.read(csvUnitModeProvider),
    );
    if (choice == null || !mounted) return BulkActionOutcome.cancelled;
    if (format == _BulkExportFormat.csv) {
      unawaited(ref.read(csvUnitModeProvider.notifier).set(choice.csvUnitMode));
    }
    final csvUnits = CsvExportUnits.forMode(
      choice.csvUnitMode,
      ref.read(settingsProvider),
    );
    final destination = choice.destination;
    // Resolved while the context is known to be mounted; used after awaits.
    final csvSaveTitle = context.l10n.settings_export_saveDivesCsvDialogTitle;
    final uddfOptions = choice.options;

    // Saving opens the native save panel, which must not be raised while a
    // modal route is up - so that path drops the progress dialog first.
    //
    // Every pop below passes rootNavigator: true. showDialog defaults to
    // useRootNavigator: true, while a bare Navigator.of(context) resolves to
    // the ShellRoute's navigator; on master-detail layouts that navigator
    // holds a single route, so a bare pop blanks the screen and strands the
    // dialog.
    final keepDialogForDelivery = destination == ExportDestination.share;
    var dialogVisible = true;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 24),
            Text(context.l10n.diveLog_export_exporting),
          ],
        ),
      ),
    );

    try {
      final repository = ref.read(diveRepositoryProvider);
      // UDDF reads each run of dives' samples as it writes them, so it starts
      // from the dives without theirs; holding every selected dive's samples
      // at once is what issue #4249 removed.
      var selectedDives = format == _BulkExportFormat.uddf
          ? [
              for (final dive in await repository.getDivesByIdsWithoutSamples(
                _selectedIds.toList(),
              ))
                dive.copyWith(profile: const []),
            ]
          : await repository.getDivesByIds(_selectedIds.toList());

      // getDivesByIds hydrates profiles but not the buddy junction, which only
      // getAllDives loads. The PDF logbook (#1017) and the CSV Buddy and Dive
      // Master columns (#1861) both read it, so attach it here, in one batched
      // query, rather than shipping an export that omits the team. UDDF loads
      // its participants separately, through its extras fetch.
      if (format == _BulkExportFormat.pdf || format == _BulkExportFormat.csv) {
        selectedDives = await ref
            .read(buddyRepositoryProvider)
            .withBuddies(selectedDives);
      }
      final exportService = ref.read(exportServiceProvider);
      final settings = ref.read(settingsProvider);
      final pdfDates = PdfDateFormatter(
        dateFormat: settings.dateFormat,
        timeFormat: settings.timeFormat,
      );
      final sites = selectedDives
          .where((d) => d.site != null)
          .map((d) => d.site!)
          .toSet()
          .toList();

      // The picker offers certification cards, so the bulk path has to supply
      // the same context the settings export does or the option does nothing.
      //
      // Best-effort, like the buddy lookup above: this personalizes the
      // document rather than defining it, so a failed read degrades to a
      // plainer export instead of no export.
      List<Certification>? certifications;
      Diver? diver;
      Uint8List? diverPhoto;
      if (format == _BulkExportFormat.pdf) {
        try {
          if (pdfOptions?.includeCertificationCards == true) {
            certifications = await ref.read(allCertificationsProvider.future);
          }
          diver = await ref.read(currentDiverProvider.future);
          // The portrait travels with the diver: passing one without the
          // other leaves the Detailed front matter on its placeholder frame.
          diverPhoto = await diverPortrait(
            diver,
            ref.read(diverPhotoLoaderProvider),
          );
        } catch (_) {
          // Keep the export going without the personalization.
        }
      }
      // Awaited, not read from the list's snapshot: an export started while
      // the types load would otherwise write every name rebuilt from its id.
      final diveTypesById = format == _BulkExportFormat.uddf
          ? const <String, DiveTypeEntity>{}
          : await diveTypesByIdOrEmpty(ref.read(diveTypesByIdProvider.future));
      final diveRolesById = format == _BulkExportFormat.pdf
          ? await diveRoleMapOrEmpty(ref.read(diveRoleMapProvider.future))
          : const <String, DiveRole>{};
      // The diver's own gear arrangement, resolved so a list exported right
      // after launch does not print the defaults (#3748).
      final gearArrangement = format == _BulkExportFormat.pdf
          ? await resolveEquipmentArrangement(ref.read)
          : EquipmentArrangement.defaults;
      if (!mounted) return BulkActionOutcome.cancelled;

      if (!keepDialogForDelivery) {
        if (!mounted) return BulkActionOutcome.cancelled;
        Navigator.of(context, rootNavigator: true).pop();
        dialogVisible = false;
      }

      final sharing = destination == ExportDestination.share;
      final path = switch (format) {
        _BulkExportFormat.pdf =>
          sharing
              ? await exportService.exportDivesToPdf(
                  selectedDives,
                  dates: pdfDates,
                  units: UnitFormatter(settings),
                  options: pdfOptions!,
                  certifications: certifications,
                  diver: diver,
                  diverPhoto: diverPhoto,
                  diveTypesById: diveTypesById,
                  diveRolesById: diveRolesById,
                  gearArrangement: gearArrangement,
                )
              : await exportService.saveDivesToPdfFile(
                  selectedDives,
                  dates: pdfDates,
                  units: UnitFormatter(settings),
                  options: pdfOptions!,
                  certifications: certifications,
                  diver: diver,
                  diverPhoto: diverPhoto,
                  diveTypesById: diveTypesById,
                  diveRolesById: diveRolesById,
                  gearArrangement: gearArrangement,
                ),
        _BulkExportFormat.csv =>
          sharing
              ? await exportService.exportDivesToCsv(
                  selectedDives,
                  units: csvUnits,
                  diveTypesById: diveTypesById,
                )
              : await exportService.saveDivesCsvToFile(
                  selectedDives,
                  dialogTitle: csvSaveTitle,
                  units: csvUnits,
                  diveTypesById: diveTypesById,
                ),
        _BulkExportFormat.uddf =>
          sharing
              ? await exportService.exportDivesToUddf(
                  selectedDives,
                  sites: sites,
                  options: uddfOptions,
                  loadDiveChunk: ref.read(uddfDiveChunksProvider)(uddfOptions),
                  extras: await ref.read(uddfDivesExtrasFetchProvider)(
                    selectedDives.map((d) => d.id).toList(growable: false),
                    uddfOptions,
                  ),
                  certificationCatalog: await ref.read(
                    allCustomCertificationsCatalogProvider.future,
                  ),
                )
              : await exportService.saveDivesToUddfFile(
                  selectedDives,
                  sites: sites,
                  options: uddfOptions,
                  loadDiveChunk: ref.read(uddfDiveChunksProvider)(uddfOptions),
                  extras: await ref.read(uddfDivesExtrasFetchProvider)(
                    selectedDives.map((d) => d.id).toList(growable: false),
                    uddfOptions,
                  ),
                  certificationCatalog: await ref.read(
                    allCustomCertificationsCatalogProvider.future,
                  ),
                ),
      };

      if (!mounted) return BulkActionOutcome.completed;
      if (dialogVisible) {
        Navigator.of(context, rootNavigator: true).pop();
        dialogVisible = false;
      }
      // A null path means the save panel was dismissed - not a failure.
      if (path == null) return BulkActionOutcome.cancelled;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.diveLog_bulkExport_success(selectedDives.length),
          ),
          backgroundColor: Colors.green,
        ),
      );
      return BulkActionOutcome.completed;
    } catch (e) {
      if (mounted) {
        if (dialogVisible) {
          Navigator.of(context, rootNavigator: true).pop();
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.diveLog_bulkExport_failed(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
      return BulkActionOutcome.failed;
    }
  }

  /// Open the new-trip form prefilled from the checked dives (issue #3658).
  /// Backing out keeps the selection; a failed read says so and keeps it.
  Future<BulkActionOutcome> _newTripFromSelection() async {
    try {
      final tripId = await newTripFromSelection(
        context,
        ref,
        _selectedIds.toList(),
      );
      return tripId == null
          ? BulkActionOutcome.cancelled
          : BulkActionOutcome.completed;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to start a trip from the selected dives',
        error: e,
        stackTrace: stackTrace,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.common_error_tryAgain)),
        );
      }
      return BulkActionOutcome.failed;
    }
  }

  /// Open the bulk edit form for the selected dives.
  ///
  /// Reports completed either way. The form leaves itself with
  /// `context.go('/dives')` rather than popping a result, so a saved edit and
  /// a cancelled one both complete the pushed route's future with null and are
  /// indistinguishable from here. Teaching it to pop a result would have to
  /// keep the `go` fallback for the deep-linked entry, and popping inside the
  /// shell navigator is what blanks a master-detail pane -- so this keeps the
  /// behavior it has always had rather than risking that for the cancel case.
  Future<BulkActionOutcome> _openBulkEdit() async {
    final ids = _selectedIds.toList();
    if (ids.isEmpty) return BulkActionOutcome.cancelled;
    // A list pushed over another page (a site's dives, say) has the form
    // come back to it on save; a go('/dives') would erase that page (#3292).
    await context.pushNamed(
      'bulkEditDives',
      queryParameters: isPushedRoute(context)
          ? const {'return': 'pop'}
          : const {},
      extra: ids,
    );
    return BulkActionOutcome.completed;
  }

  /// Open the 3D comparison view for the selected dives.
  ///
  /// Opening the comparison IS the action, so it completes as soon as the
  /// view has been shown; there is nothing to cancel out of.
  Future<BulkActionOutcome> _compareIn3d() async {
    final ids = _selectedIds.toList();
    if (ids.length < 2) return BulkActionOutcome.cancelled;
    await context.pushNamed('compareDives3d', extra: ids);
    return BulkActionOutcome.completed;
  }

  /// One tap policy for every dive row, in every view mode.
  ///
  /// Outside selection mode a held modifier turns a tap into an implicit
  /// entry -- the one path that still evaporates at zero checked. Shift extends
  /// from the anchor, falling back to the highlighted row.
  void _handleRowTap(String id, List<DiveSummary> dives) {
    if (SelectableListScope.isShiftPressed()) {
      _selectRangeTo(id, dives);
      return;
    }
    if (SelectableListScope.isModifierPressed()) {
      _modifierTap(id, dives.map((d) => d.id).toList());
      return;
    }
    // No-op when the id is gone. A stale tap callback firing after the list
    // reloaded must not open or toggle an arbitrary other dive, and must not
    // throw on an emptied list the way `orElse: () => dives.first` would.
    final index = dives.indexWhere((d) => d.id == id);
    if (index < 0) return;
    _handleItemTap(dives[index]);
  }

  void _handleItemTap(DiveSummary dive) {
    if (_isSelectionMode) {
      _toggleSelection(dive.id);
      return;
    }
    _openDive(dive);
  }

  /// Opens [dive] the way a list tap does outside selection mode. The search
  /// row's jump list calls this directly: its rows may not be in the list
  /// at all, so selecting them would do nothing visible.
  Future<void> _openDive(DiveSummary dive) async {
    // Opening another dive leaves the one the pane shows: unsaved changes
    // there are asked about before the highlight moves (issue #4527). The
    // dive already open leaves nothing behind.
    if (dive.id != widget.selectedId) {
      final left = await ref.read(appExitGuardProvider).mayLeave();
      if (!mounted) return;
      if (!left) {
        _refusedOpen.value++;
        return;
      }
    }
    // In map mode, call onItemTapForMap instead of navigating
    if (widget.isMapMode && widget.onItemTapForMap != null) {
      // Also update the visual selection highlight
      if (widget.onItemSelected != null) {
        _selectionFromList = true;
        widget.onItemSelected!(dive.id);
      }
      widget.onItemTapForMap!(dive);
      return;
    }

    // Highlight the dive in all modes.
    ref.read(highlightedDiveIdProvider.notifier).state = dive.id;
    forgetClosedPane(ref, RecordListSection.dives);

    // In card/list modes, also navigate (table mode uses double-tap instead).
    if (widget.onItemSelected != null) {
      // Master-detail mode: notify parent to open detail pane
      _selectionFromList = true;
      widget.onItemSelected!(dive.id);
    } else {
      // Standalone mode: navigate to detail page. PUSH (not go): go()
      // replaces the stack, leaving system back with nothing to pop -- it
      // would close the app (#647).
      context.push('/dives/${dive.id}');
    }
  }

  /// Takes the list to [dive], found by its typed dive number (#3744), and
  /// opens it. The search has just cleared, so the whole list is on its way
  /// back: the dive is paged in behind that reload, its trip opened if it
  /// was folded, and its row shown at the top once laid out. It lands on the
  /// row itself, as the scrubber does, not on an offset estimated from the
  /// average row height, which a long log of uneven rows misses by dozens of
  /// dives. The table scrolls to the highlighted dive itself.
  ///
  /// Where opening pushes the dive's page over the list (a phone), the list
  /// lands first: under that page it is no longer laid out, so its row could
  /// not be built, and going back would find the list short of the dive.
  Future<void> _jumpToDive(DiveSummary dive) async {
    if (ref.read(diveListViewModeProvider) == ListViewMode.table) {
      _openDive(dive);
      return;
    }
    final opensOverList = !widget.isMapMode && widget.onItemSelected == null;
    if (!opensOverList) _openDive(dive);
    final request = ++_jumpRequests;
    final jump = ++_numberJumps;
    // Only the latest jump opens its dive, landed or not.
    void openOverList() {
      if (opensOverList && mounted && request == _jumpRequests) {
        _openDive(dive);
      }
    }

    var loaded = false;
    try {
      loaded = await ref
          .read(paginatedDiveListProvider.notifier)
          .loadUntil(dive.id);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to load the dive list through a typed dive number',
        error: e,
        stackTrace: stackTrace,
      );
    }
    if (!mounted) return;
    if (jump != _numberJumps || !loaded) {
      openOverList();
      return;
    }
    // Only a list grouped by trip folds dives away; opening the trip of an
    // ungrouped one would change its saved folds for nothing.
    final tripId = dive.tripId;
    if (tripId != null &&
        ref.read(diveListGroupTripsProvider) &&
        ref.read(collapsedTripIdsProvider).contains(tripId)) {
      ref.read(collapsedTripIdsProvider.notifier).expand(tripId);
    }
    _lastScrolledToId = dive.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final listContext = _listBodyKey.currentContext;
      if (mounted && jump == _numberJumps && listContext != null) {
        _landOnDive(listContext, dive.id, toTop: true);
      }
      openOverList();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _showSortSheet(BuildContext context) {
    final sort = ref.read(diveSortProvider);

    showSortBottomSheet<DiveSortField>(
      context: context,
      title: context.l10n.diveLog_sort_title,
      currentField: sort.field,
      currentDirection: sort.direction,
      fields: DiveSortField.values,
      getFieldDisplayName: (field) => field.localizedName(context.l10n),
      getFieldIcon: (field) => field.icon,
      onSortChanged: (field, direction) {
        ref
            .read(settingsProvider.notifier)
            .setDiveSort(SortState(field: field, direction: direction));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final viewMode = ref.watch(diveListViewModeProvider);
    final filter = ref.watch(diveFilterProvider);
    // Watched here so the menus, built when they open, read it loaded: the
    // installed pack is read only once something listens (issue #5127).
    ref.watch(speciesBatchAvailableProvider);

    // Table mode uses a completely different data path (full Dive objects
    // instead of DiveSummary) and renders a DiveTableView widget.
    if (viewMode == ListViewMode.table) {
      return _buildTableModeScaffold(context, filter);
    }

    // isLoadingMore is left out: only the trailing loader row shows it, and
    // that row watches the provider itself. Watching it here re-rendered every
    // card on screen each time a page load started (#3506).
    final paginatedAsync = ref.watch(
      paginatedDiveListProvider.select(_withoutLoadingFlag),
    );

    final loadedDives = paginatedAsync.value?.dives ?? [];
    final visibleIds = loadedDives.map((d) => d.id).toList();
    // Dives past the loaded pages: Select All loads them before checking
    // (#5022), and stays on until they are checked too.
    final hasUnloadedRows = paginatedAsync.value?.hasMore ?? false;

    // Drop checked dives that fell out of the filtered, searched or sorted
    // list, so the count always matches what is on screen and a bulk action
    // can never reach a dive the user cannot see. pruneToSettled is a no-op
    // when nothing changed, which is what keeps this off a rebuild loop.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _selection.pruneToSettled(
          paginatedAsync,
          (page) => page.dives.map((d) => d.id),
        );
      }
    });

    return SelectableListScope(
      controller: _selection,
      selectableIds: visibleIds,
      loadAllIds: _loadAllDiveIds,
      child: ValueListenableBuilder<SelectionState>(
        valueListenable: _selection,
        builder: (context, selection, _) {
          // Built inside the builder so rows re-render as checks change.
          final content = paginatedAsync.when(
            data: (paginatedState) => paginatedState.dives.isEmpty
                ? _buildEmptyState(context, filter.hasActiveFilters)
                : _buildDiveList(
                    context,
                    paginatedState,
                    filter.hasActiveFilters,
                  ),
            // A deco filter waits for the dive analysis, which says how far
            // it has got (#4461).
            loading: () => const DecoAnalysisProgress(),
            error: (error, stack) => _buildErrorState(context, error),
          );
          // The search row sits OUTSIDE the loading and empty states, so a
          // search that matches nothing never takes its own field away.
          final body = Column(
            children: [
              DiveSearchHeader(
                onOpenDive: _openDive,
                onJumpToDive: _jumpToDive,
                onEscape: selection.isActive ? _selection.exit : null,
              ),
              const MisplacedLogbookBanner(),
              Expanded(child: content),
            ],
          );

          if (!widget.showAppBar) {
            // Used inside MasterDetailScaffold - no Scaffold wrapper
            return Column(
              children: [
                if (selection.isActive)
                  _buildSelectionBar(
                    loadedDives,
                    loadAll: _loadAllDives,
                    hasUnloadedRows: hasUnloadedRows,
                  )
                else
                  _buildCompactAppBar(context, filter),
                Expanded(child: body),
              ],
            );
          }

          // Standalone mode with full Scaffold
          return LayoutBuilder(
            builder: (context, constraints) => Scaffold(
              appBar: selection.isActive
                  ? _buildSelectionAppBar(
                      loadedDives,
                      loadAll: _loadAllDives,
                      hasUnloadedRows: hasUnloadedRows,
                    )
                  : _buildAppBar(
                      context,
                      filter,
                      foldSort: constraints.maxWidth < _kFoldSortWidth,
                      foldFestiveMark:
                          constraints.maxWidth <
                          _kFoldFestiveMarkWidth +
                              (ModalRoute.of(context)?.impliesAppBarDismissal ??
                                      false
                                  ? kToolbarHeight
                                  : 0),
                    ),
              body: body,
              floatingActionButton: selection.isActive
                  ? null
                  : widget.floatingActionButton,
            ),
          );
        },
      ),
    );
  }

  /// "812 dives", or "34 of 812 dives" while a filter is active (#2669);
  /// null until the first page loads.
  SubtitleText? _countSubtitle(BuildContext context) =>
      diveCountSubtitle(context, ref.watch(diveListCountProvider));

  AppBar _buildAppBar(
    BuildContext context,
    DiveFilterState filter, {
    String? title,
    List<Widget> extraActions = const [],
    bool foldSort = false,
    bool foldFestiveMark = false,
  }) {
    return AppBar(
      title: FeatureAppBarTitle(
        featureId: 'dives',
        title: title ?? context.l10n.diveLog_listPage_compactTitle,
        subtitle: _countSubtitle(context),
      ),
      actions: [
        ...extraActions,
        if (!foldFestiveMark) const FestiveTodayAction(),
        if (widget.onMapViewToggle != null)
          IconButton(
            icon: Icon(
              Icons.map,
              color: widget.isMapViewActive
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
            tooltip: context.l10n.diveLog_listPage_tooltip_mapView,
            onPressed: widget.onMapViewToggle,
          )
        else
          IconButton(
            icon: const Icon(Icons.map),
            tooltip: context.l10n.diveLog_listPage_tooltip_mapView,
            onPressed: () => context.push('/dives/activity'),
          ),
        const DiveSearchAction(),
        if (!foldSort)
          IconButton(
            icon: const Icon(Icons.sort),
            tooltip: context.l10n.diveLog_listPage_tooltip_sort,
            onPressed: () => _showSortSheet(context),
          ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert),
          onSelected: (value) {
            if (value == 'sort') {
              _showSortSheet(context);
            } else if (value == festiveMenuValue) {
              final motif = FestiveCalendar.today();
              if (motif != null) showFestiveAbout(context, motif);
            } else if (value == 'numbering') {
              showDiveNumberingDialog(context);
            } else if (value == 'match_sites') {
              context.push('/dives/match-sites');
            } else if (value == fetchConditionsMenuValue) {
              logFailure(
                fetchConditionsForLogbook(context, ref),
                _DiveListContentState,
                'fetch conditions for all dives',
              );
            } else if (value == 'data_quality') {
              context.push('/dives/quality');
            } else if (value == 'find_species') {
              unawaited(findSpeciesInLogbook(context));
            } else if (value == 'group_trips') {
              ref.read(settingsProvider.notifier).toggleGroupTripsInDiveList();
            } else if (value == 'expand_all_trips') {
              ref.read(collapsedTripIdsProvider.notifier).expandAll();
            } else if (value == 'collapse_all_trips') {
              ref
                  .read(collapsedTripIdsProvider.notifier)
                  .collapseAll(_visibleTripIds());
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
                if (foldFestiveMark)
                  if (FestiveCalendar.today() case final motif?)
                    festiveMenuEntry(context, motif),
                if (foldSort)
                  PopupMenuItem(
                    value: 'sort',
                    child: Row(
                      children: [
                        const Icon(Icons.sort),
                        const SizedBox(width: 12),
                        Text(context.l10n.diveLog_listPage_tooltip_sort),
                      ],
                    ),
                  ),
                ...selectItemsMenuEntries(
                  context,
                  onSelect: _selection.enterExplicit,
                  offersReading: true,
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
                  value: 'group_trips',
                  child: _groupingMenuRow(
                    context,
                    icon: Icons.card_travel,
                    label: context.l10n.diveLog_listPage_menuGroupTrips,
                    // The active state reads as a tinted icon and label, matching the
                    // view-mode entries directly above rather than a checkbox.
                    isActive: ref.watch(diveListGroupTripsProvider),
                  ),
                ),
                if (ref.watch(diveListGroupingEnabledProvider)) ...[
                  PopupMenuItem(
                    value: 'expand_all_trips',
                    child: _groupingMenuRow(
                      context,
                      icon: Icons.unfold_more,
                      label: context.l10n.diveLog_listPage_menuExpandAllTrips,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'collapse_all_trips',
                    child: _groupingMenuRow(
                      context,
                      icon: Icons.unfold_less,
                      label: context.l10n.diveLog_listPage_menuCollapseAllTrips,
                    ),
                  ),
                ],
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: 'numbering',
                  child: Row(
                    children: [
                      const Icon(Icons.format_list_numbered),
                      const SizedBox(width: 12),
                      Text(context.l10n.diveLog_listPage_menuDiveNumbering),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'match_sites',
                  child: Row(
                    children: [
                      const Icon(Icons.add_location_alt_outlined),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          context.l10n.diveLog_listPage_menuMatchSites,
                        ),
                      ),
                    ],
                  ),
                ),
                fetchConditionsMenuItem(context),
                PopupMenuItem(
                  value: 'data_quality',
                  child: Row(
                    children: [
                      const Icon(Icons.rule),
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
                ?findSpeciesInLogbookMenuItem(
                  context,
                  available: ref.read(speciesBatchAvailableProvider),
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
    );
  }

  /// Compact app bar for master pane in split view
  Widget _buildCompactAppBar(BuildContext context, DiveFilterState filter) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final foldSort = constraints.maxWidth < _kFoldSortWidth;
        final foldFestiveMark =
            constraints.maxWidth <
            _kFoldFestiveMarkWidth +
                (widget.showBackButton ? kToolbarHeight : 0);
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
              // A list pushed over the page that opened it (a site's dives,
              // say) leads with the way back to that page (#3292).
              if (widget.showBackButton)
                const BackButton()
              else
                const SizedBox(width: 8),
              // Expanded, and no Spacer: the title must be the row's only
              // flexible child (see trip_list_content for the detail). This
              // bar was already right-aligned with a bare title plus Spacer,
              // but a non-flexible title overflows rather than yielding once
              // a locale makes it long.
              Expanded(
                child: FeatureAppBarTitle(
                  featureId: 'dives',
                  title: context.l10n.diveLog_listPage_compactTitle,
                  subtitle: _countSubtitle(context),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (!foldFestiveMark) const FestiveTodayAction(),
              // Map toggle: shown in detailed/compact mode only.
              // In table mode, TableModeLayout manages the map toggle.
              if (widget.onMapViewToggle != null)
                MapViewToggleButton(
                  isActive: widget.isMapViewActive,
                  onToggle: widget.onMapViewToggle!,
                )
              else if (ref.read(diveListViewModeProvider) != ListViewMode.table)
                IconButton(
                  icon: const Icon(Icons.map, size: 20),
                  tooltip: context.l10n.diveLog_listPage_tooltip_mapView,
                  onPressed: () => context.push('/dives/activity'),
                ),
              const DiveSearchAction(iconSize: 20),
              if (!foldSort)
                IconButton(
                  icon: const Icon(Icons.sort, size: 20),
                  tooltip: context.l10n.diveLog_listPage_tooltip_sort,
                  onPressed: () => _showSortSheet(context),
                ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, size: 20),
                onSelected: (value) {
                  if (value == 'sort') {
                    _showSortSheet(context);
                  } else if (value == festiveMenuValue) {
                    final motif = FestiveCalendar.today();
                    if (motif != null) showFestiveAbout(context, motif);
                  } else if (value == 'numbering') {
                    showDiveNumberingDialog(context);
                  } else if (value == 'match_sites') {
                    context.push('/dives/match-sites');
                  } else if (value == fetchConditionsMenuValue) {
                    logFailure(
                      fetchConditionsForLogbook(context, ref),
                      _DiveListContentState,
                      'fetch conditions for all dives',
                    );
                  } else if (value == 'data_quality') {
                    context.push('/dives/quality');
                  } else if (value == 'find_species') {
                    unawaited(findSpeciesInLogbook(context));
                  } else if (value == 'group_trips') {
                    ref
                        .read(settingsProvider.notifier)
                        .toggleGroupTripsInDiveList();
                  } else if (value == 'expand_all_trips') {
                    ref.read(collapsedTripIdsProvider.notifier).expandAll();
                  } else if (value == 'collapse_all_trips') {
                    ref
                        .read(collapsedTripIdsProvider.notifier)
                        .collapseAll(_visibleTripIds());
                  } else if (value.startsWith('view_')) {
                    final mode = ListViewMode.fromName(
                      value.replaceFirst('view_', ''),
                    );
                    ref
                        .read(settingsProvider.notifier)
                        .setDiveListViewMode(mode);
                  }
                },
                itemBuilder: (context) {
                  final currentMode = ref.read(diveListViewModeProvider);
                  return logbookMenuEntries(
                    [
                      if (foldFestiveMark)
                        if (FestiveCalendar.today() case final motif?)
                          festiveMenuEntry(context, motif),
                      if (foldSort)
                        PopupMenuItem(
                          value: 'sort',
                          child: Row(
                            children: [
                              const Icon(Icons.sort, size: 20),
                              const SizedBox(width: 12),
                              Text(context.l10n.diveLog_listPage_tooltip_sort),
                            ],
                          ),
                        ),
                      ...selectItemsMenuEntries(
                        context,
                        onSelect: _selection.enterExplicit,
                        offersReading: true,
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
                        value: 'group_trips',
                        child: _groupingMenuRow(
                          context,
                          icon: Icons.card_travel,
                          label: context.l10n.diveLog_listPage_menuGroupTrips,
                          // The active state reads as a tinted icon and label,
                          // matching the view-mode entries directly above
                          // rather than a checkbox.
                          isActive: ref.watch(diveListGroupTripsProvider),
                        ),
                      ),
                      if (ref.watch(diveListGroupingEnabledProvider)) ...[
                        PopupMenuItem(
                          value: 'expand_all_trips',
                          child: _groupingMenuRow(
                            context,
                            icon: Icons.unfold_more,
                            label: context
                                .l10n
                                .diveLog_listPage_menuExpandAllTrips,
                          ),
                        ),
                        PopupMenuItem(
                          value: 'collapse_all_trips',
                          child: _groupingMenuRow(
                            context,
                            icon: Icons.unfold_less,
                            label: context
                                .l10n
                                .diveLog_listPage_menuCollapseAllTrips,
                          ),
                        ),
                      ],
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'numbering',
                        child: Row(
                          children: [
                            const Icon(Icons.format_list_numbered, size: 20),
                            const SizedBox(width: 12),
                            Text(
                              context.l10n.diveLog_listPage_menuDiveNumbering,
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'match_sites',
                        child: Row(
                          children: [
                            const Icon(
                              Icons.add_location_alt_outlined,
                              size: 20,
                            ),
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
                      PopupMenuItem(
                        value: 'data_quality',
                        child: Row(
                          children: [
                            const Icon(Icons.rule, size: 20),
                            const SizedBox(width: 12),
                            Flexible(
                              child: Text(
                                context.l10n.dataQuality_badge_tooltip,
                              ),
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
                      ?findSpeciesInLogbookMenuItem(
                        context,
                        available: ref.read(speciesBatchAvailableProvider),
                        iconSize: 20,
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
          ),
        );
      },
    );
  }

  /// Dive-specific bulk actions.
  ///
  /// The baseline select-all, deselect-all and delete controls come from
  /// [SelectionAppBar], so they are deliberately absent here. This list is
  /// computed once and handed to both shells, which is what stops the master
  /// pane from silently offering fewer actions than the full-width bar.
  ///
  /// [loadAll] returns every dive the list shows; see [_buildSelectionBar].
  List<BulkAction> _bulkActions(Future<List<DiveSummary>?> Function() loadAll) {
    return [
      BulkAction(
        id: 'combine',
        icon: Icons.merge_type,
        label: context.l10n.diveLog_selection_tooltip_combine,
        minCount: 2,
        onInvoke: _combineSelected,
      ),
      BulkAction(
        id: 'compare3d',
        changesData: false,
        icon: Icons.view_in_ar,
        label: context.l10n.diveLog_selection_tooltip_compare3d,
        minCount: 2,
        onInvoke: _compareIn3d,
      ),
      BulkAction(
        id: 'export',
        changesData: false,
        icon: Icons.upload,
        label: context.l10n.diveLog_selection_tooltip_export,
        onInvoke: _showExportDialog,
      ),
      BulkAction(
        id: 'bulk_edit',
        icon: Icons.edit,
        label: context.l10n.diveLog_selection_tooltip_edit,
        onInvoke: _openBulkEdit,
      ),
      BulkAction(
        id: 'date_range',
        changesData: false,
        // Builds the selection instead of acting on it, so it is the one
        // action that must leave the mode standing.
        exitsSelectionOnComplete: false,
        icon: Icons.date_range,
        label: context.l10n.diveLog_selection_tooltip_selectDateRange,
        // Operates on the visible list rather than the selection, so it is
        // useful with nothing checked.
        alwaysEnabled: true,
        onInvoke: () => _selectByDateRange(loadAll),
      ),
      // A new trip made from the checked dives (issue #3658). After the
      // inline icons, so it sits in the overflow menu with its label and the
      // phone bar keeps room for Deselect All.
      BulkAction(
        id: 'new_trip',
        icon: Icons.card_travel,
        label: context.l10n.diveLog_selection_tooltip_newTrip,
        onInvoke: _newTripFromSelection,
      ),
      // Re-parse the checked dives from their stored raw data (#224). The
      // parser is native, so a browser has nothing to offer here.
      if (ref.watch(deviceCapabilitiesProvider).diveComputerDownload)
        BulkAction(
          id: 'reparse',
          icon: Icons.refresh,
          label: context.l10n.diveLog_selection_tooltip_reparse,
          onInvoke: () =>
              reparseSelectedDives(context, ref, _selectedIds.toList()),
        ),
      // Missing weather for the checked dives, from the archive (#4329). Only
      // needs the network, so unlike Re-parse it is offered everywhere.
      fetchConditionsBulkAction(
        context,
        ref,
        selected: () => _selectedIds.toSet(),
      ),
      // One computer as the primary source of the checked dives (#6318).
      setPrimarySourceBulkAction(
        context,
        ref,
        selected: () => _selectedIds.toSet(),
      ),
      // Find species in the checked dives' photos and videos (#5127), where
      // this device can run the models and a pack is installed.
      if (ref.watch(speciesBatchAvailableProvider))
        findSpeciesBulkAction(context, selected: () => _selectedIds.toSet()),
      // Logbook rules on the checked dives, previewed first (#3513). Last,
      // so the existing inline actions keep their places.
      rulesBulkAction(
        context,
        ref,
        subject: RuleSubject.dives,
        selected: () => _selectedIds.toSet(),
      ),
    ];
  }

  /// Contextual bar for the full-width standalone layout; see
  /// [_buildSelectionBar].
  SelectionAppBar _buildSelectionAppBar(
    List<DiveSummary> dives, {
    Future<List<DiveSummary>?> Function()? loadAll,
    bool hasUnloadedRows = false,
  }) {
    return _selectionBar(
      dives,
      loadAll: loadAll,
      hasUnloadedRows: hasUnloadedRows,
      shell: SelectionBarShell.appBar,
      maxInlineActions: 5,
    );
  }

  /// Contextual bar for the master pane, which is too narrow for every icon.
  ///
  /// Same actions, same order; only the inline/overflow split differs.
  ///
  /// [dives] are the loaded dives. A paged list passes [loadAll], which
  /// loads the rest and returns every dive, for Select All and Select by date
  /// range (#5022); without it [dives] is taken as every dive.
  Widget _buildSelectionBar(
    List<DiveSummary> dives, {
    Future<List<DiveSummary>?> Function()? loadAll,
    bool hasUnloadedRows = false,
  }) {
    return _selectionBar(
      dives,
      loadAll: loadAll,
      hasUnloadedRows: hasUnloadedRows,
      shell: SelectionBarShell.pane,
      maxInlineActions: 1,
    );
  }

  SelectionAppBar _selectionBar(
    List<DiveSummary> dives, {
    required Future<List<DiveSummary>?> Function()? loadAll,
    required bool hasUnloadedRows,
    required SelectionBarShell shell,
    required int maxInlineActions,
  }) {
    return SelectionAppBar(
      controller: _selection,
      selectableIds: dives.map((d) => d.id).toList(),
      loadAllIds: loadAll == null
          ? null
          : () async {
              final all = await loadAll();
              return all == null ? null : [for (final dive in all) dive.id];
            },
      hasUnloadedRows: hasUnloadedRows,
      actions: _bulkActions(loadAll ?? () async => dives),
      shell: shell,
      onDelete: _confirmAndDelete,
      maxInlineActions: maxInlineActions,
    );
  }

  /// Build the layout for table mode content.
  ///
  /// Table mode uses the [allDivesForTableProvider] (full Dive objects with
  /// filters and sorting applied) instead of the paginated DiveSummary list.
  ///
  /// When used inside [TableModeLayout] (showAppBar: false), this provides
  /// only the compact app bar (filter chips, sort controls) and the table.
  /// The outer Scaffold, profile panel, map, and column settings are all
  /// managed by [TableModeLayout].
  Widget _buildTableModeScaffold(BuildContext context, DiveFilterState filter) {
    // Pass the real dive list, not an empty one. Passing const [] made
    // select-all vanish and select-by-date-range select nothing whenever the
    // list was in table mode.
    final tableAsync = ref.watch(allDivesForTableProvider);
    final tableDives = tableAsync.value ?? const [];
    final visibleIds = tableDives.map((d) => d.id).toList();

    // Same pruning the list path does: drop checked dives that fell out of
    // the visible list, so the count always matches what is on screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _selection.pruneToSettled(tableAsync, (rows) => rows.map((d) => d.id));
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
          final content = _buildTableView(context, filter);

          // Table mode has no app bar of its own: "Select items" sits in the
          // page header's overflow menu, and the contextual bar opens above
          // the table while selecting.
          return Column(
            children: [
              if (selection.isActive)
                _buildSelectionBar(
                  tableDives.map((d) => DiveSummary.fromDive(d)).toList(),
                ),
              DiveSearchHeader(
                onOpenDive: _openDive,
                onJumpToDive: _jumpToDive,
                onEscape: selection.isActive ? _selection.exit : null,
              ),
              const MisplacedLogbookBanner(),
              Expanded(child: content),
            ],
          );
        },
      ),
    );
  }

  /// Build the DiveTableView widget from the full-Dive provider.
  Widget _buildTableView(BuildContext context, DiveFilterState filter) {
    final divesAsync = ref.watch(allDivesForTableProvider);
    // Built once above the table, as for the list tiles, so the Dive Type
    // column shows the diver's names and localized built-ins.
    final diveTypeLabelResolver = watchDiveTypeLabelResolver(ref, context.l10n);

    return divesAsync.when(
      loading: () => const DecoAnalysisProgress(),
      error: (e, s) => _buildErrorState(context, e),
      data: (dives) {
        if (dives.isEmpty) {
          return _buildEmptyState(context, filter.hasActiveFilters);
        }
        return Column(
          children: [
            Expanded(
              child: DiveTableView(
                dives: dives,
                diveTypeLabelResolver: diveTypeLabelResolver,
                onDiveTapDown: (id) {
                  // Rows carry a double-tap, so onDiveTap only resolves after
                  // the double-tap timer -- long after this fires. A modified
                  // click is a selection gesture, not a navigation one:
                  // moving the highlight here would overwrite the very anchor
                  // the shift-click is about to extend from.
                  if (_isSelectionMode ||
                      SelectableListScope.isShiftPressed() ||
                      SelectableListScope.isModifierPressed()) {
                    return;
                  }
                  ref.read(highlightedDiveIdProvider.notifier).state = id;
                  // The same row again sets no new highlight; the pane is reopened all
                  // the same, so it is no longer one the diver emptied (#3301).
                  forgetClosedPane(ref, RecordListSection.dives);
                },
                onDiveTap: (id) {
                  // Table mode now honours modifier and shift clicks too, so
                  // selection works the same way as in the list view modes.
                  final summaries = dives
                      .map((d) => DiveSummary.fromDive(d))
                      .toList();
                  if (SelectableListScope.isShiftPressed()) {
                    _selectRangeTo(id, summaries);
                  } else if (SelectableListScope.isModifierPressed()) {
                    _modifierTap(id, summaries.map((d) => d.id).toList());
                  } else if (_isSelectionMode) {
                    _toggleSelection(id);
                  }
                },
                onDiveDoubleTap: (id) {
                  if (_isSelectionMode) return;
                  context.push('/dives/$id');
                },
                selectedIds: _selectedIds,
                isSelectionMode: _isSelectionMode,
                highlightedId: ref.watch(highlightedDiveIdProvider),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDiveList(
    BuildContext context,
    PaginatedDiveListState paginatedState,
    bool hasActiveFilters,
  ) {
    final dives = paginatedState.dives;

    // Calculate value range for card coloring based on active attribute.
    // Watched rather than read: the list no longer rebuilds while a page
    // loads (#3506), so a changed setting would otherwise wait for the next
    // change to the dives themselves.
    final (colorAttribute, gradientPreset, gradientStart, gradientEnd) = ref
        .watch(
          settingsProvider.select(
            (s) => (
              s.cardColorAttribute,
              s.cardColorGradientPreset,
              s.cardColorGradientStart,
              s.cardColorGradientEnd,
            ),
          ),
        );
    final colorValues = dives
        .map((d) => getCardColorValue(d, colorAttribute))
        .whereType<double>();
    final minValue = colorValues.isNotEmpty
        ? colorValues.reduce((a, b) => a < b ? a : b)
        : null;
    final maxValue = colorValues.isNotEmpty
        ? colorValues.reduce((a, b) => a > b ? a : b)
        : null;
    final gradientColors = resolveGradientColors(
      presetName: gradientPreset,
      customStart: gradientStart,
      customEnd: gradientEnd,
    );

    // Built once for the whole list, not per row: the lookup map is shared by
    // every tile and only this widget subscribes to the dive-type list.
    final diveTypeLabelResolver = watchDiveTypeLabelResolver(ref, context.l10n);
    final diveTypeShortLabelResolver = watchDiveTypeShortLabelResolver(
      ref,
      context.l10n,
    );
    final diveTypeListVisibilityPredicate =
        watchDiveTypeListVisibilityPredicate(ref);
    final diveTypeIdOrder = watchDiveTypeIdOrder(ref);

    // Trip grouping (#1193). Disabled unless the toggle is on, the sort is
    // chronological and the view mode is a card mode; see
    // [diveListGroupingEnabledProvider].
    final groupingEnabled = ref.watch(diveListGroupingEnabledProvider);
    final collapsedTripIds = ref.watch(collapsedTripIdsProvider);
    final tripTotals =
        ref.watch(tripDiveCountsProvider).whenOrNull(data: (m) => m) ??
        const <String, int>{};

    // The collapsed set is the only authority on what is folded. There used
    // to be a render-time override keeping the open dive's trip expanded,
    // and on desktop, where a dive is nearly always open, it silently undid
    // every header tap on that trip. Revealing a dive inside a collapsed trip
    // is an event instead: the scroll-to-selected path expands the trip once
    // (see _retryScrollOnceAfterExpand), after which the header works.
    final sections = buildDiveListSections(
      dives: dives,
      groupingEnabled: groupingEnabled,
      collapsedTripIds: collapsedTripIds,
      tripTotals: tripTotals,
    );
    _lastSections = sections;
    _lastShowedPausedNotice = ref.watch(diveListGroupingPausedBySortProvider);

    // Taps, ranges and prev/next walk what the diver can actually see, so a
    // shift-range never sweeps up rows folded inside a collapsed trip.
    final visibleDives = visibleDivesOf(sections);
    final navStops = diveListNavStops(sections);

    // With every trip collapsed no row is left to report that it shows no
    // optional stat, and the list may change its width before one is back.
    if (visibleDives.isEmpty) _optionalStatsShown = 0;

    // Load full Dive objects when the active card shows a field DiveSummary
    // does not carry. A compact slot can name any field too (#3229).
    final cardConfig = ref.watch(
      ref.watch(diveListViewModeProvider) == ListViewMode.compact
          ? compactCardConfigProvider
          : detailedCardConfigProvider,
    );
    final needsFullDive = [
      for (final slot in cardConfig.slots)
        if (!CardViewConfig.optionalSlotIds.contains(slot.slotId)) slot.field,
      ...cardConfig.optionalFields.take(_optionalStatsShown),
      ...cardConfig.extraFields,
    ].any((f) => !DiveField.summaryFields.contains(f));
    final Map<String, Dive> fullDiveLookup;
    if (needsFullDive) {
      final divesAsync = ref.watch(allDivesForTableProvider);
      final fullDives = divesAsync.whenOrNull(data: (d) => d) ?? [];
      fullDiveLookup = {for (final d in fullDives) d.id: d};
    } else {
      fullDiveLookup = {};
    }

    // One closure over every per-build value, shared by all the sliver
    // builders below. Hoisting these to fields would risk a row reading a
    // stale one; a closure cannot.
    Widget rowFor(DiveListEntry entry) {
      final dive = entry.dive;
      final isSelected = _selectedIds.contains(dive.id);
      final isMasterSelected = widget.selectedId == dive.id;
      final isHighlighted = ref.watch(highlightedDiveIdProvider) == dive.id;
      // Shared renderer: honours the active view mode and card config, and
      // keeps the home Recent dives list in sync (#506). Nothing here varies
      // with grouping, which is what keeps a grouped card exactly as wide as
      // a loose one (#1193).
      final item = DiveListItem(
        summary: dive,
        diveTypeLabelResolver: diveTypeLabelResolver,
        diveTypeShortLabelResolver: diveTypeShortLabelResolver,
        diveTypeListVisibilityPredicate: diveTypeListVisibilityPredicate,
        diveTypeIdOrder: diveTypeIdOrder,
        fullDive: fullDiveLookup[dive.id],
        optionalStatsShown: _optionalStatsShown,
        // The flat index, not a position within the section: the badge
        // numbers dives by their place in the whole list.
        diveNumber: dive.diveNumber ?? entry.flatIndex + 1,
        colorValue: getCardColorValue(dive, colorAttribute),
        minValueInList: minValue,
        maxValueInList: maxValue,
        gradientStartColor: gradientColors.start,
        gradientEndColor: gradientColors.end,
        isSelectionMode: _isSelectionMode,
        isChecked: isSelected,
        isHighlighted: isMasterSelected || isHighlighted,
        onTap: () => _handleRowTap(dive.id, visibleDives),
      );
      return KeyboardListItem(navigationKey: dive.id, child: item);
    }

    Widget sliverForEntries(List<DiveListEntry> entries) {
      return SliverList.builder(
        itemCount: entries.length,
        itemBuilder: (context, index) => rowFor(entries[index]),
      );
    }

    return RefreshIndicator(
      // Every loaded page, not refresh()'s first one alone: the selection is
      // pruned to the rows that come back, so that would uncheck the rest.
      onRefresh: AppHaptics.of(context).refreshing(
        () => ref.read(paginatedDiveListProvider.notifier).reloadLoadedPages(),
      ),
      child: Column(
        children: [
          Expanded(
            child: KeyboardListNavigator(
              keys: navStops.keys,
              resync: _refusedOpen,
              currentKey:
                  widget.selectedId ?? ref.watch(highlightedDiveIdProvider),
              onLoadRest: _loadRestOfList,
              onMove: (key) {
                if (navStops.groupOfHeader(key) != null) return;
                moveListCursor(
                  context,
                  canOpen: !_isSelectionMode && widget.onItemSelected != null,
                  open: () => _handleRowTap(key, visibleDives),
                  highlight: () =>
                      ref.read(highlightedDiveIdProvider.notifier).state = key,
                );
              },
              onActivate: (key) {
                final tripId = navStops.groupOfHeader(key);
                if (tripId != null) {
                  ref.read(collapsedTripIdsProvider.notifier).toggle(tripId);
                } else {
                  _handleRowTap(key, visibleDives);
                }
              },
              onExpand: (key) {
                final tripId = navStops.groupOfHeader(key);
                if (tripId != null && collapsedTripIds.contains(tripId)) {
                  ref.read(collapsedTripIdsProvider.notifier).expand(tripId);
                }
              },
              onCollapse: (key) {
                final header = navStops.headerFor(key);
                if (header == null) return null;
                final tripId = navStops.groupOfHeader(header)!;
                if (!collapsedTripIds.contains(tripId)) {
                  ref.read(collapsedTripIdsProvider.notifier).collapseAll([
                    tripId,
                  ]);
                }
                return header;
              },
              child: DiveListScrubber(
                key: _listBodyKey,
                controller: _scrollController,
                loadedDives: dives,
                groupingEnabled: groupingEnabled,
                collapsedTripIds: collapsedTripIds,
                onLand: _landOnDive,
                busy: _restLoads > 0,
                selectedDiveId:
                    widget.selectedId ?? ref.watch(highlightedDiveIdProvider),
                child: NotificationListener<CompactOptionalStatsShown>(
                  onNotification: _onOptionalStatsShown,
                  child: CustomScrollView(
                    controller: _scrollController,
                    // Lets rows that all fit still be pulled to refresh.
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      if (ref.watch(diveListGroupingPausedBySortProvider))
                        SliverToBoxAdapter(
                          child: _buildGroupingPausedNotice(context),
                        ),
                      for (final (index, section) in sections.indexed)
                        if (section is TripSection)
                          _buildTripSectionSliver(
                            context,
                            section,
                            sliverForEntries,
                            diveListTripHeaderKey(index, section.tripId),
                          )
                        else
                          sliverForEntries(section.entries),
                      // Its own consumer, so a page load starting or finishing
                      // rebuilds this row alone rather than every card (#3506).
                      SliverToBoxAdapter(
                        child: Consumer(
                          builder: (context, ref, _) {
                            final latest = ref
                                .watch(paginatedDiveListProvider)
                                .value;
                            if (latest == null ||
                                !(latest.hasMore || latest.isLoadingMore)) {
                              return const SizedBox.shrink();
                            }
                            return _buildTrailingRow(context, latest);
                          },
                        ),
                      ),
                      // Clears the FAB, matching the old list's bottom padding.
                      const SliverToBoxAdapter(
                        child: SizedBox(height: _kListBottomSpacer),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// One row of the trip-grouping menu entries.
  ///
  /// Mirrors [ListViewModeToggle.menuItems]: a 20px leading icon, a 12px gap,
  /// then the label, with the active entry tinted to the primary colour
  /// rather than marked with a checkbox. Keeping the two identical is what
  /// stops the grouping entries reading as a different kind of control from
  /// the view modes they sit under.
  Widget _groupingMenuRow(
    BuildContext context, {
    required IconData icon,
    required String label,
    bool isActive = false,
  }) {
    final primary = Theme.of(context).colorScheme.primary;
    return Row(
      children: [
        Icon(icon, size: 20, color: isActive ? primary : null),
        const SizedBox(width: 12),
        // Flexible, unlike the shorter entries above: an icon plus a label
        // like "Collapse all trips" already overruns the popup's default
        // width, and the longer locales are longer still.
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: isActive
                ? TextStyle(color: primary, fontWeight: FontWeight.w600)
                : null,
          ),
        ),
      ],
    );
  }

  /// Trip ids present in the loaded list.
  ///
  /// Collapse all folds what is on screen, not every trip the diver has ever
  /// logged: folding away trips they cannot see would be invisible work with
  /// a surprising effect later.
  List<String> _visibleTripIds() {
    final dives =
        ref.read(paginatedDiveListProvider).value?.dives ??
        const <DiveSummary>[];
    return dives.map((d) => d.tripId).whereType<String>().toSet().toList();
  }

  /// Explains why the trip headers are missing while the toggle is on.
  ///
  /// Not folded into the active-filters bar: that bar only exists when a
  /// filter is active, and a paused grouping is not a filter. The toggle stays
  /// on and stays checked, so nothing the diver set reverts behind their back
  /// (#1193).
  Widget _buildGroupingPausedNotice(BuildContext context) {
    final theme = Theme.of(context);
    final sort = ref.watch(diveSortProvider);
    return Padding(
      key: const ValueKey('grouping_paused_notice'),
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
      child: Row(
        children: [
          Icon(
            Icons.info_outline,
            size: 16,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              context.l10n.diveLog_listPage_groupingPausedBySort(
                sort.field.localizedName(context.l10n),
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          TextButton(
            onPressed: () {
              ref
                  .read(settingsProvider.notifier)
                  .setDiveSort(
                    const SortState(
                      field: DiveSortField.date,
                      direction: SortDirection.descending,
                    ),
                  );
            },
            child: Text(context.l10n.diveLog_listPage_groupingPausedAction),
          ),
        ],
      ),
    );
  }

  /// The trailing loader or retry row.
  ///
  /// Deliberately a built widget rather than a scroll listener alone: when the
  /// list shrinks under a position already at the bottom, or when collapsed
  /// trips leave a freshly loaded page almost entirely invisible, Flutter
  /// clamps the offset during layout without notifying scroll listeners.
  /// Building this row is the only signal that survives (#1610), and the kick
  /// it schedules still checks the offset once layout is done (#3506).
  Widget _buildTrailingRow(
    BuildContext context,
    PaginatedDiveListState paginatedState,
  ) {
    if (paginatedState.loadMoreFailed) {
      return _buildLoadMoreFailedRow(context);
    }
    _loadNextPageIfStranded(paginatedState);
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Center(child: CircularProgressIndicator()),
    );
  }

  /// Check every dive of the trip [tripId], whose loaded dives are
  /// [loadedIds].
  ///
  /// A trip that goes on past the loaded pages loads the rest of the list
  /// first (#5022); see [_tripMayContinue].
  void _checkTrip(String tripId, List<String> loadedIds) {
    if (!_tripMayContinue(tripId)) {
      _selection.selectAll([..._selectedIds, ...loadedIds]);
      return;
    }
    logFailure(
      _selection.selectAllAfterLoading(() async {
        final kept = _selectedIds.toList();
        final dives = await _loadAllDives();
        if (dives == null) return null;
        return [
          ...kept,
          for (final dive in dives)
            if (dive.tripId == tripId) dive.id,
        ];
      }),
      DiveListContent,
      'check a trip',
    );
  }

  /// Whether the trip [tripId] may have dives past the loaded pages.
  ///
  /// Only the last trip on screen can go on past them, and only while it
  /// holds fewer dives than the trip has; any other trip is all there. Until
  /// the trips' dive counts arrive that is unknown, so it may go on.
  bool _tripMayContinue(String tripId) {
    final last = _lastSections.isEmpty ? null : _lastSections.last;
    final hasMore = ref.read(paginatedDiveListProvider).value?.hasMore ?? false;
    final countsKnown = ref.read(tripDiveCountsProvider).hasValue;
    return hasMore &&
        last is TripSection &&
        last.tripId == tripId &&
        (!countsKnown || last.isPartial);
  }

  /// One trip: a faint full-bleed band behind a pinned header and its dives.
  ///
  /// The band is a [DecoratedSliver] rather than a widget wrapping the rows,
  /// for two reasons. It keeps the rows lazily built, and it makes the grouped
  /// region WIDER than the cards it contains rather than narrower, which is
  /// the whole constraint of #1193. Nothing in here may touch the cards' own
  /// margins.
  Widget _buildTripSectionSliver(
    BuildContext context,
    TripSection section,
    Widget Function(List<DiveListEntry>) sliverForEntries,
    String navigationKey,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final groupIds = section.entries.map((e) => e.dive.id).toList();
    final checkedInGroup = groupIds.where(_selectedIds.contains).length;
    // A trip going on past the loaded pages is not all checked while the
    // dives there are not: it reads mixed, and a tap checks the rest rather
    // than clearing the loaded ones.
    final allChecked =
        checkedInGroup == groupIds.length && !_tripMayContinue(section.tripId);
    final bool? groupChecked = checkedInGroup == 0
        ? false
        : (allChecked ? true : null);

    return DecoratedSliver(
      decoration: BoxDecoration(
        // The band is the only thing besides the header marking the group,
        // now that the side rail was dropped, so it has to be legible rather
        // than merely present.
        //
        // Checked on a simulator rather than guessed at. The dive cards are
        // near-white and nearly fill the band's width, so only the margins
        // and the gaps between cards show the tint at all: a faint alpha
        // reads as nothing, and raising it a little only darkens thin
        // slivers. It takes close to the full container colour for the group
        // to read as one block. 0.14 and 0.38 were both too weak on device.
        color: scheme.secondaryContainer.withValues(alpha: 0.9),
        border: Border(
          top: BorderSide(color: scheme.secondary, width: 2),
          bottom: BorderSide(color: scheme.secondary, width: 2),
        ),
      ),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverPersistentHeader(
            pinned: true,
            delegate: TripGroupHeaderDelegate(
              section: section,
              extent: tripGroupHeaderExtent(context),
              onToggle: () => ref
                  .read(collapsedTripIdsProvider.notifier)
                  .toggle(section.tripId),
              onOpenTrip: () => context.push('/trips/${section.tripId}'),
              navigationKey: navigationKey,
              isSelectionMode: _isSelectionMode,
              groupChecked: groupChecked,
              onGroupCheckedChanged: (_) {
                if (allChecked) {
                  _selection.replaceChecked(
                    _selectedIds.where((id) => !groupIds.contains(id)).toList(),
                  );
                } else {
                  _checkTrip(section.tripId, groupIds);
                }
              },
            ),
          ),
          if (!section.collapsed) sliverForEntries(section.entries),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, bool hasActiveFilters) {
    if (hasActiveFilters) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.filter_list_off,
              size: 80,
              color: Theme.of(
                context,
              ).colorScheme.primary.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 16),
            Text(
              context.l10n.diveLog_emptyFiltered_title,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              context.l10n.diveLog_emptyFiltered_subtitle,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => closeDiveSearch(context, ref, collapse: false),
              icon: const Icon(Icons.clear_all),
              label: Text(context.l10n.diveLog_emptyFiltered_clearFilters),
            ),
          ],
        ),
      );
    }

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.waves,
            size: 80,
            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 16),
          Text(
            context.l10n.diveLog_empty_title,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            context.l10n.diveLog_empty_subtitle,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          // Hidden beside an open form: it reads as the form's submit button
          // but only reopens the create form (issue #3192).
          if (!MasterDetailFormScope.hidesCreateOf(context)) ...[
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => showAddDiveBottomSheet(
                context: context,
                onLogManually: () {
                  if (ResponsiveBreakpoints.isMasterDetail(context)) {
                    final routerState = GoRouterState.of(context);
                    // A filter can empty the list while the pane still
                    // shows a dive: its unsaved work is asked about first.
                    context.goInPlaceGuarded(
                      '${routerState.uri.path}?mode=new',
                    );
                  } else {
                    context.push('/dives/new');
                  }
                },
                onPlanDive: () => context.push(
                  '/dives/new',
                  extra: const DivePrefill(isPlanned: true),
                ),
              ),
              icon: const Icon(Icons.add),
              label: Text(context.l10n.diveLog_empty_logFirstDive),
            ),
          ],
        ],
      ),
    );
  }

  /// Trailing row shown when loading another page failed.
  ///
  /// A spinner here would claim work is happening when nothing is, and the
  /// diver would have no way to ask again except by scrolling (#1610).
  Widget _buildLoadMoreFailedRow(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              context.l10n.diveLog_error_loadingDives,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              key: const ValueKey('load_more_retry'),
              onPressed: () =>
                  ref.read(paginatedDiveListProvider.notifier).loadNextPage(),
              icon: const Icon(Icons.refresh),
              label: Text(context.l10n.diveLog_error_retry),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState(BuildContext context, Object error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.error_outline,
              size: 64,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 16),
            Text(
              context.l10n.diveLog_error_loadingDives,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              error.toString(),
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () =>
                  ref.read(paginatedDiveListProvider.notifier).refresh(),
              icon: const Icon(Icons.refresh),
              label: Text(context.l10n.diveLog_error_retry),
            ),
          ],
        ),
      ),
    );
  }
}
