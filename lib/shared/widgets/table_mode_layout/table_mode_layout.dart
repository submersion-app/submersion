import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/router/section_navigation.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/providers/table_details_pane_provider.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_scaffold.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_summary_scope.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/shared/widgets/title_with_subtitle.dart';
import 'package:submersion/shared/models/subtitle_text.dart';

/// A shared layout widget that manages the table mode state machine for all
/// entity sections (Dives, Sites, Buddies, etc.).
///
/// Encapsulates the layout decisions for toggling between:
/// - Full-width table only
/// - Table + detail pane (via MasterDetailScaffold)
/// - Table + map side-by-side
/// - Table + map + detail pane
/// - Table + profile panel (Dives only)
///
/// The state machine is driven by three boolean flags:
/// - Details ON/OFF (persisted via [tableDetailsPaneProvider])
/// - Map ON/OFF (managed externally via [isMapViewActive])
/// - Profile ON/OFF (managed externally via [showProfilePanel])
///
/// Profile and Details are mutually exclusive: toggling one disables the other.
/// The caller is responsible for wiring [showProfilePanel] and
/// [onProfileToggled] to the appropriate provider.
class TableModeLayout extends ConsumerWidget {
  /// Section identifier used for provider keys and URL state (e.g., 'dives').
  final String sectionKey;

  /// The detail pane's [MasterDetailScaffold.sectionId], when the section's
  /// list view uses a different one from [sectionKey]. The pane's memory
  /// (see `closedPaneRecordProvider`) is keyed by it, and the table and the
  /// list must share that memory (#3301).
  final String? paneSectionId;

  /// Title shown in the app bar.
  final String appBarTitle;

  /// Optional muted line under [appBarTitle], such as the entry count.
  final SubtitleText? appBarSubtitle;

  /// Replaces the title and its subtitle line when set, such as a section
  /// switch that carries its own count line (#3437). [appBarTitle] still
  /// names the page.
  final Widget? appBarTitleWidget;

  /// The header's toolbar height, for an [appBarTitleWidget] taller than a
  /// standard toolbar at large text; the standard height when null.
  final double? appBarToolbarHeight;

  /// Wraps the phone layout's app bar, selection bar included, so a host
  /// that slides the page sideways can hold the bar still (#3465). Not used
  /// on desktop, where nothing slides.
  final PreferredSizeWidget Function(PreferredSizeWidget bar)? phoneAppBarPin;

  /// The table content widget (EntityTableView or similar).
  final Widget tableContent;

  /// Builder for the detail pane when an item is selected.
  final Widget Function(BuildContext, String) detailBuilder;

  /// Builder for the summary view when no item is selected.
  final Widget Function(BuildContext) summaryBuilder;

  /// Builder for the edit pane when editing an existing item.
  final Widget Function(
    BuildContext,
    String,
    void Function(String),
    VoidCallback,
  )?
  editBuilder;

  /// Builder for creating a new item.
  final Widget Function(BuildContext, void Function(String), VoidCallback)?
  createBuilder;

  /// Pre-built map widget. When non-null, the map toggle button appears.
  final Widget? mapContent;

  /// Pre-built profile panel widget (Dives only). When non-null, the profile
  /// toggle button appears.
  final Widget? profilePanelContent;

  /// Column settings action rendered with the view toggles (left of divider).
  final Widget? columnSettingsAction;

  /// Additional app bar actions (search, sort, overflow menu, etc.).
  final List<Widget>? appBarActions;

  /// Currently selected entity ID for the detail pane.
  final String? selectedId;

  /// The record the detail pane reopens when the table is returned to; see
  /// [MasterDetailScaffold.rememberedSelectedId].
  final AsyncValue<String?>? rememberedSelectedId;

  /// Callback when an entity row is tapped.
  final void Function(String) onEntitySelected;

  /// Callback when an entity row is double-tapped.
  final void Function(String)? onEntityDoubleTap;

  /// Whether multi-selection mode is active.
  final bool isSelectionMode;

  /// Set of currently selected entity IDs in multi-selection mode.
  final Set<String> selectedIds;

  /// Callback when selection changes in multi-selection mode.
  final void Function(String)? onSelectionChanged;

  /// Custom app bar to show during selection mode.
  final PreferredSizeWidget? selectionAppBar;

  /// Floating action button.
  final Widget? floatingActionButton;

  /// Whether the map view is currently active.
  final bool isMapViewActive;

  /// Callback when the map toggle is pressed. If null and [mapContent] is null,
  /// the map toggle button is hidden.
  final VoidCallback? onMapViewToggle;

  /// Whether the profile panel is currently visible (Dives only).
  ///
  /// The caller reads the appropriate provider and passes the value here.
  /// Defaults to false (profile panel hidden).
  final bool showProfilePanel;

  /// Called when the user taps the profile toggle button.
  ///
  /// The caller is responsible for updating the provider and handling mutual
  /// exclusion with other panels. When non-null and [profilePanelContent] is
  /// provided, the profile toggle button is interactive.
  final VoidCallback? onProfileToggled;

  const TableModeLayout({
    super.key,
    required this.sectionKey,
    this.paneSectionId,
    required this.appBarTitle,
    this.appBarSubtitle,
    this.appBarTitleWidget,
    this.appBarToolbarHeight,
    this.phoneAppBarPin,
    required this.tableContent,
    required this.detailBuilder,
    required this.summaryBuilder,
    required this.onEntitySelected,
    this.editBuilder,
    this.createBuilder,
    this.mapContent,
    this.profilePanelContent,
    this.columnSettingsAction,
    this.appBarActions,
    this.selectedId,
    this.rememberedSelectedId,
    this.onEntityDoubleTap,
    this.isSelectionMode = false,
    this.selectedIds = const {},
    this.onSelectionChanged,
    this.selectionAppBar,
    this.floatingActionButton,
    this.isMapViewActive = false,
    this.onMapViewToggle,
    this.showProfilePanel = false,
    this.onProfileToggled,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDesktop = ResponsiveBreakpoints.isMasterDetail(context);
    final showDetails =
        isDesktop && ref.watch(tableDetailsPaneProvider(sectionKey));
    final showMap = isMapViewActive && mapContent != null;
    final showProfile = profilePanelContent != null && showProfilePanel;

    // Pre-compute toggle actions so the closures capture the correct context
    // and ref without relying on closures inside builder callbacks.
    final toggleActions = _buildToggleActions(
      context,
      ref,
      isDesktop: isDesktop,
      showDetails: showDetails,
    );

    if (showDetails) {
      // When details pane is active, profile and map are mutually exclusive.
      return _buildWithDetailPane(
        context,
        ref,
        showMap: showMap && !showProfile,
        showProfile: showProfile && !showMap,
        toggleActions: toggleActions,
      );
    }

    // No detail pane -- full-width layouts
    return _buildFullWidth(context, toggleActions, showMap, showProfile);
  }

  /// Build the layout with the detail pane active via MasterDetailScaffold.
  Widget _buildWithDetailPane(
    BuildContext context,
    WidgetRef ref, {
    required bool showMap,
    required bool showProfile,
    required List<Widget> toggleActions,
  }) {
    return MasterDetailScaffold(
      sectionId: paneSectionId ?? sectionKey,
      rememberedSelectedId: rememberedSelectedId,
      masterBuilder: (context, onItemSelected, mdsSelectedId) {
        return _TableModeMaster(
          appBarTitle: appBarTitle,
          appBarSubtitle: appBarSubtitle,
          appBarTitleWidget: appBarTitleWidget,
          appBarToolbarHeight: appBarToolbarHeight,
          tableContent: tableContent,
          mapContent: showMap ? mapContent : null,
          profilePanelContent: showProfile ? profilePanelContent : null,
          toggleActions: toggleActions,
          selectionAppBar: isSelectionMode ? selectionAppBar : null,
          isSelectionMode: isSelectionMode,
          selectedId: selectedId,
          paneSelectedId: mdsSelectedId,
          onItemSelected: onItemSelected,
        );
      },
      detailBuilder: detailBuilder,
      summaryBuilder: summaryBuilder,
      editBuilder: editBuilder,
      createBuilder: createBuilder,
      floatingActionButton: floatingActionButton,
    );
  }

  /// Build a full-width layout (no detail pane).
  Widget _buildFullWidth(
    BuildContext context,
    List<Widget> toggleActions,
    bool showMap,
    bool showProfile,
  ) {
    final body = _buildBody(context, showMap, showProfile);
    final pin = ResponsiveBreakpoints.isMasterDetail(context)
        ? null
        : phoneAppBarPin;
    final PreferredSizeWidget bar = isSelectionMode && selectionAppBar != null
        ? selectionAppBar!
        : AppBar(
            toolbarHeight: appBarToolbarHeight,
            title:
                appBarTitleWidget ??
                TitleWithSubtitle(
                  title: Text(appBarTitle),
                  subtitle: appBarSubtitle,
                ),
            actions: toggleActions,
          );

    return Scaffold(
      appBar: pin?.call(bar) ?? bar,
      body: body,
      floatingActionButton: floatingActionButton,
    );
  }

  /// Compose the body widget based on map and profile state.
  Widget _buildBody(BuildContext context, bool showMap, bool showProfile) {
    // Map ON: full-page on mobile, side-by-side split on desktop
    if (showMap) {
      if (ResponsiveBreakpoints.isMobile(context)) {
        return mapContent!;
      }

      final leftColumn = showProfile
          ? Column(
              children: [
                profilePanelContent!,
                Expanded(child: tableContent),
              ],
            )
          : tableContent;

      return Row(
        children: [
          Expanded(child: leftColumn),
          const VerticalDivider(width: 1, thickness: 1),
          Expanded(child: mapContent!),
        ],
      );
    }

    // Profile ON, no map: Column with profile panel above table
    if (showProfile) {
      return Column(
        children: [
          profilePanelContent!,
          Expanded(child: tableContent),
        ],
      );
    }

    // Default: full-width table only
    return tableContent;
  }

  /// Points the detail pane being turned on at the highlighted row, so it
  /// opens on the row the table shows lit instead of the summary.
  ///
  /// Only here, not whenever the pane is built: other pages link straight to
  /// `?selected=<id>` without touching the highlight, which outlives the list
  /// it was set in, so a pane opening with its page keeps the URL's choice.
  /// A create or edit form left in the URL when the pane was turned off is
  /// kept too, rather than moved onto a row nobody chose to edit.
  void _openHighlightedInPane(BuildContext context) {
    final id = selectedId;
    final router = GoRouter.maybeOf(context);
    if (id == null || router == null) return;
    final uri = router.state.uri;
    if (uri.queryParameters.containsKey('mode')) return;
    if (uri.queryParameters['selected'] == id) return;
    context.goInPlace(
      uri
          .replace(queryParameters: {...uri.queryParameters, 'selected': id})
          .toString(),
    );
  }

  /// Build the list of toggle action buttons for the app bar.
  List<Widget> _buildToggleActions(
    BuildContext context,
    WidgetRef ref, {
    required bool isDesktop,
    required bool showDetails,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final actions = <Widget>[];

    // Profile toggle (Dives only, appears when both content and callback exist)
    if (profilePanelContent != null && onProfileToggled != null) {
      actions.add(
        IconButton(
          key: const ValueKey('profile_toggle'),
          icon: Icon(
            Icons.area_chart,
            color: showProfilePanel ? colorScheme.primary : null,
          ),
          tooltip: context.l10n.tableMode_tooltip_toggleProfilePanel,
          onPressed: () {
            onProfileToggled?.call();
            // When details pane is active, profile and map are mutually
            // exclusive: turning profile ON turns map OFF.
            if (!showProfilePanel && showDetails && isMapViewActive) {
              onMapViewToggle?.call();
            }
          },
        ),
      );
    }

    // Details toggle (desktop only)
    if (isDesktop) {
      final isDetailsActive = ref.watch(tableDetailsPaneProvider(sectionKey));
      actions.add(
        IconButton(
          key: const ValueKey('details_toggle'),
          icon: Icon(
            Icons.vertical_split,
            color: isDetailsActive ? colorScheme.primary : null,
          ),
          tooltip: context.l10n.tableMode_tooltip_toggleDetailPane,
          onPressed: () {
            final newValue = !ref.read(tableDetailsPaneProvider(sectionKey));
            ref.read(tableDetailsPaneProvider(sectionKey).notifier).state =
                newValue;
            ref
                .read(settingsProvider.notifier)
                .setShowDetailsPaneForSection(sectionKey, newValue);
            if (newValue) _openHighlightedInPane(context);
          },
        ),
      );
    }

    // Map toggle (when map support is available)
    if (mapContent != null || onMapViewToggle != null) {
      actions.add(
        IconButton(
          key: const ValueKey('map_toggle'),
          icon: Icon(
            Icons.map,
            color: isMapViewActive ? colorScheme.primary : null,
          ),
          tooltip: isMapViewActive ? 'Hide map' : 'Show map',
          onPressed: () {
            onMapViewToggle?.call();
            // When details pane is active, map and profile are mutually
            // exclusive: turning map ON turns profile OFF.
            if (!isMapViewActive && showDetails && showProfilePanel) {
              onProfileToggled?.call();
            }
          },
        ),
      );
    }

    // Column settings (grouped with view toggles, left of divider)
    if (columnSettingsAction != null) {
      actions.add(columnSettingsAction!);
    }

    // Vertical divider between view toggles and table-specific actions
    if (appBarActions != null &&
        appBarActions!.isNotEmpty &&
        actions.isNotEmpty) {
      actions.add(
        SizedBox(
          height: 24,
          child: VerticalDivider(
            width: 16,
            thickness: 1,
            color: colorScheme.outlineVariant,
          ),
        ),
      );
    }

    // Table-specific actions (search, sort, column settings, overflow, etc.)
    if (appBarActions != null) {
      actions.addAll(appBarActions!);
    }

    return actions;
  }
}

/// The master pane content when used inside MasterDetailScaffold.
///
/// Renders the app bar as a regular widget (not a Scaffold app bar) since
/// MasterDetailScaffold already provides the outer Scaffold.
///
/// Bridges provider-driven [selectedId] changes to MasterDetailScaffold's
/// URL-based selection via [onItemSelected], at the end of the frame that
/// rebuilt the table with the new highlight (issue #2982).
///
/// The sync used to wait 500ms so a double-tap's [context.push] would land
/// first, but the table stays mounted under the pushed page, so the late
/// [router.go] clobbered the push, and every click lagged the detail pane.
/// Syncing post-frame orders it the other way: the first tap's pointer-down
/// sets the highlight and the route follows within that frame, well before
/// the second tap can complete, so the push lands on top of it.
class _TableModeMaster extends StatefulWidget {
  final String appBarTitle;
  final SubtitleText? appBarSubtitle;
  final Widget? appBarTitleWidget;
  final double? appBarToolbarHeight;
  final Widget tableContent;
  final Widget? mapContent;
  final Widget? profilePanelContent;
  final List<Widget> toggleActions;
  final PreferredSizeWidget? selectionAppBar;
  final bool isSelectionMode;
  final String? selectedId;

  /// The id the detail pane shows now, from MasterDetailScaffold's route.
  final String? paneSelectedId;
  final void Function(String?)? onItemSelected;

  const _TableModeMaster({
    required this.appBarTitle,
    this.appBarSubtitle,
    this.appBarTitleWidget,
    this.appBarToolbarHeight,
    required this.tableContent,
    required this.toggleActions,
    this.mapContent,
    this.profilePanelContent,
    this.selectionAppBar,
    this.isSelectionMode = false,
    this.selectedId,
    this.paneSelectedId,
    this.onItemSelected,
  });

  @override
  State<_TableModeMaster> createState() => _TableModeMasterState();
}

class _TableModeMasterState extends State<_TableModeMaster> {
  bool _syncScheduled = false;

  /// Whether this table's page route is the one on top. A page pushed over
  /// it, the full dive page say, still sees highlight changes reach this
  /// table underneath.
  bool _routeIsCurrent = true;

  /// A sync skipped while another page covered the table, run once it pops.
  bool _syncDeferred = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Depending on the route being current brings this back when that
    // changes, so a sync deferred under a pushed page runs once it pops.
    _routeIsCurrent = ModalRoute.isCurrentOf(context) ?? true;
    if (_syncDeferred && _routeIsCurrent) _scheduleSync();
  }

  @override
  void didUpdateWidget(_TableModeMaster oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedId != oldWidget.selectedId) _scheduleSync();
  }

  /// Routes the detail pane to [selectedId] once the current frame ends.
  /// Navigating during build is not allowed, and several highlight changes
  /// in one frame collapse into a single navigation to the last of them.
  void _scheduleSync() {
    if (_syncScheduled) return;
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      if (!mounted) return;
      // The full dive page steps to a neighbour by setting the highlight;
      // going to the list route now would replace that page with the table.
      if (!_routeIsCurrent) {
        _syncDeferred = true;
        return;
      }
      _syncDeferred = false;
      // The embedded detail page steps to a neighbour by setting the
      // highlight and going to the route itself; nothing is left to do.
      if (widget.selectedId == widget.paneSelectedId) return;
      widget.onItemSelected?.call(widget.selectedId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasOverlay =
        widget.mapContent != null || widget.profilePanelContent != null;
    return Column(
      children: [
        if (widget.isSelectionMode && widget.selectionAppBar != null)
          widget.selectionAppBar!
        else
          AppBar(
            toolbarHeight: widget.appBarToolbarHeight,
            title:
                widget.appBarTitleWidget ??
                // Back to the summary while the pane beside the table shows
                // a record (#5330).
                MasterDetailSummaryLink(
                  child: TitleWithSubtitle(
                    title: Text(widget.appBarTitle),
                    subtitle: widget.appBarSubtitle,
                  ),
                ),
            actions: widget.toggleActions,
          ),
        if (widget.profilePanelContent != null) widget.profilePanelContent!,
        if (widget.mapContent != null) Expanded(child: widget.mapContent!),
        Expanded(flex: hasOverlay ? 2 : 1, child: widget.tableContent),
      ],
    );
  }
}
