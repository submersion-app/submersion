import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/app/app_exit_guard.dart';
import 'package:submersion/core/router/pushed_route.dart';
import 'package:submersion/core/router/section_navigation.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/detail_scroll_retainer.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_form_scope.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_route_scope.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_summary_scope.dart';
import 'package:submersion/shared/widgets/master_detail/master_pane_width_provider.dart';
import 'package:submersion/shared/widgets/master_detail/remembered_selection.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';

export 'package:submersion/shared/widgets/master_detail/master_pane_width_provider.dart'
    show kMasterPaneWidth, masterPaneWidthProvider, MasterPaneWidthNotifier;

/// Width of the space reserved for the detail pane, subtracted from the
/// available width when computing the resize maximum so the detail pane
/// always keeps a usable minimum width.
const double _kDetailPaneReservedWidth = 400;

/// Width of the draggable divider between the master and detail panes.
const double _kResizeHandleWidth = 8;

/// A create button that [MasterDetailScaffold] re-targets at its create
/// handler instead of wrapping in its own tap and semantics layer, so the
/// button alone decides when it takes taps, focus and semantics.
abstract interface class MasterDetailCreateFab implements Widget {
  /// This button, calling [onPressed] when pressed.
  Widget withOnPressed(VoidCallback onPressed);
}

/// Mode for the detail pane in master-detail layout.
enum DetailPaneMode {
  /// Viewing item details (default)
  view,

  /// Editing an existing item
  edit,

  /// Creating a new item
  create,
}

/// A responsive master-detail layout widget.
///
/// On desktop (>=800px): Shows a split view with master (list) on the left
/// and detail/summary on the right.
///
/// On mobile (<800px): Shows only the master pane, with navigation to
/// detail pages handled by the caller.
///
/// Supports multiple modes via URL query params:
/// - `?<queryParamKey>=id` - View mode (detail)
/// - `?<queryParamKey>=id&mode=edit` - Edit mode
/// - `?mode=new` - Create mode
/// - `?view=map` - Map view (requires mapBuilder)
///
/// The [queryParamKey] defaults to `'selected'` but can be customized
/// to avoid collisions when multiple MasterDetailScaffolds share a route.
///
/// Example usage:
/// ```dart
/// MasterDetailScaffold(
///   sectionId: 'dives',
///   masterBuilder: (context, onSelect, selectedId) => DiveListContent(
///     onItemSelected: onSelect,
///     selectedId: selectedId,
///   ),
///   detailBuilder: (context, id) => DiveDetailContent(diveId: id),
///   summaryBuilder: (context) => DiveSummaryWidget(),
///   editBuilder: (context, id, onSaved, onCancel) => DiveEditContent(...),
///   createBuilder: (context, onSaved, onCancel) => DiveEditContent(...),
/// )
/// ```
class MasterDetailScaffold extends ConsumerStatefulWidget {
  /// Section identifier used for URL query params (e.g., 'dives', 'sites')
  final String sectionId;

  /// Builder for the master (list) pane.
  ///
  /// Receives:
  /// - [onItemSelected]: Callback to select an item (pass null to deselect)
  /// - [selectedId]: Currently selected item ID (null if none)
  final Widget Function(
    BuildContext context,
    void Function(String?) onItemSelected,
    String? selectedId,
  )
  masterBuilder;

  /// Builder for the detail pane when an item is selected (view mode).
  final Widget Function(BuildContext context, String itemId) detailBuilder;

  /// Builder for the summary view when no item is selected.
  final Widget Function(BuildContext context) summaryBuilder;

  /// Builder for the edit pane when editing an existing item.
  /// If null, edit mode will navigate to the full page.
  ///
  /// Receives:
  /// - [itemId]: The ID of the item being edited
  /// - [onSaved]: Callback when save completes (pass the saved item ID)
  /// - [onCancel]: Callback when user cancels editing
  final Widget Function(
    BuildContext context,
    String itemId,
    void Function(String savedId) onSaved,
    VoidCallback onCancel,
  )?
  editBuilder;

  /// Builder for creating a new item.
  /// If null, create mode will navigate to the full page.
  ///
  /// Receives:
  /// - [onSaved]: Callback when save completes (pass the new item ID)
  /// - [onCancel]: Callback when user cancels creation
  final Widget Function(
    BuildContext context,
    void Function(String savedId) onSaved,
    VoidCallback onCancel,
  )?
  createBuilder;

  /// Builder for the map pane when map view is active.
  /// If provided, enables map view toggle functionality.
  ///
  /// Receives:
  /// - [selectedId]: Currently selected item ID (for highlighting on map)
  /// - [onItemSelected]: Callback when map marker is tapped
  final Widget Function(
    BuildContext context,
    String? selectedId,
    void Function(String?) onItemSelected,
  )?
  mapBuilder;

  /// Floating action button for the master pane.
  final Widget? floatingActionButton;

  /// Optional callback invoked when the FAB is pressed.
  /// When provided, this replaces the default create-mode navigation.
  final VoidCallback? onFabPressed;

  /// Fixed width of the master pane in pixels (default [kMasterPaneWidth]).
  final double masterWidth;

  /// Route path to navigate to on mobile when an item is selected.
  /// Defaults to '/$sectionId/:id'
  final String Function(String id)? mobileDetailRoute;

  /// Route path for mobile edit page. Defaults to '/$sectionId/:id/edit'
  final String Function(String id)? mobileEditRoute;

  /// Route path for mobile create page. Defaults to '/$sectionId/new'
  final String? mobileCreateRoute;

  /// URL query parameter key used for the selected item ID.
  ///
  /// Defaults to `'selected'`. Customize this when multiple
  /// MasterDetailScaffolds share the same route path to prevent
  /// one scaffold's selection from being read by another.
  final String queryParamKey;

  /// The record to reopen in the detail pane when the list is built without
  /// one in its address: the list's last-opened record, resolved with
  /// [rememberedListedId] against what the list currently shows (#3301).
  ///
  /// Loading makes the pane wait for the list; data(null) leaves it on the
  /// summary. Null (the default) turns restoring off, for screens that are
  /// not lists of records. Only a wide window restores, and never a pushed
  /// list, a map view, or a pane the diver emptied on that same record (see
  /// [closedPaneRecordProvider]).
  final AsyncValue<String?>? rememberedSelectedId;

  const MasterDetailScaffold({
    super.key,
    required this.sectionId,
    required this.masterBuilder,
    required this.detailBuilder,
    required this.summaryBuilder,
    this.editBuilder,
    this.createBuilder,
    this.floatingActionButton,
    this.onFabPressed,
    this.masterWidth = kMasterPaneWidth,
    this.mobileDetailRoute,
    this.mobileEditRoute,
    this.mobileCreateRoute,
    this.mapBuilder,
    this.queryParamKey = 'selected',
    this.rememberedSelectedId,
  });

  @override
  ConsumerState<MasterDetailScaffold> createState() =>
      _MasterDetailScaffoldState();
}

class _MasterDetailScaffoldState extends ConsumerState<MasterDetailScaffold> {
  /// Last known scroll offset of the detail pane, preserved across item
  /// selections so switching between items keeps the same section in view.
  /// Mutated on scroll without setState (it must not trigger a rebuild); read
  /// when a new detail is built. See [DetailScrollRetainer].
  double _detailScrollOffset = 0;

  /// Whether this mount has decided about reopening
  /// [MasterDetailScaffold.rememberedSelectedId]. Decided once: a record the
  /// diver opens, or a list that resolves later, never reopens anything after.
  bool _restoreSettled = false;

  /// The query this scaffold last read at its own address, under a
  /// [MasterDetailRouteScope]; see [_query].
  Map<String, String> _scopedQuery = const {};

  /// The URL's query parameters, or under a [MasterDetailRouteScope] whose
  /// path is not the current one, the ones last read at that path. A hidden
  /// tab then keeps its own selection rather than reading the other tab's.
  Map<String, String> get _query {
    final uri = GoRouterState.of(context).uri;
    final scopePath = MasterDetailRouteScope.pathOf(context);
    if (scopePath == null) return uri.queryParameters;
    if (uri.path == scopePath) _scopedQuery = uri.queryParameters;
    return _scopedQuery;
  }

  /// The list address this scaffold's URL changes go to: its
  /// [MasterDetailRouteScope]'s path, or the current one. Under a scope, a
  /// save that lands after the diver switched tabs returns to its own tab
  /// instead of writing its id into the other tab's address.
  String get _ownPath =>
      MasterDetailRouteScope.pathOf(context) ??
      GoRouterState.of(context).uri.path;

  /// Get the currently selected item ID from URL query params
  String? get _selectedId => _query[widget.queryParamKey];

  /// Get the current mode from URL query params
  DetailPaneMode get _mode {
    final modeParam = _query['mode'];
    switch (modeParam) {
      case 'edit':
        return DetailPaneMode.edit;
      case 'new':
        return DetailPaneMode.create;
      default:
        return DetailPaneMode.view;
    }
  }

  /// Check if map view is active from URL query params
  bool get _isMapView => _query['view'] == 'map';

  /// Navigate to view mode for an item
  ///
  /// URL changes here go through [SectionNavigation.goInPlace]: a pushed list
  /// (a site's dives, say) replaces its own URL and keeps the page it was
  /// opened from, where go() would erase it and the back arrow (#3292).
  ///
  /// Changing the selection leaves the record the pane shows: unsaved work
  /// held there is asked about first (issue #4527).
  Future<void> _onItemSelected(String? itemId) async {
    // The record already shown leaves nothing behind: no need to ask. The
    // pane may show something else in its place (a dive list's pane showing
    // a site, `&site=`): the selection's address drops that, so it leaves.
    final key = widget.queryParamKey;
    final showsElse = _query.keys.any((k) => k != key && k != 'view');
    final leaving =
        itemId != _selectedId || _mode != DetailPaneMode.view || showsElse;
    if (leaving && (!await _mayLeaveShown() || !mounted)) return;
    final currentPath = _ownPath;

    if (ResponsiveBreakpoints.isMasterDetail(context)) {
      // Desktop: Update URL with query param, preserving map view state
      if (itemId != null) {
        if (_isMapView) {
          // Preserve map view when selecting from map
          context.goInPlace('$currentPath?$key=$itemId&view=map');
        } else {
          context.goInPlace('$currentPath?$key=$itemId');
        }
      } else {
        // An emptied pane stays empty when the list is returned to, while
        // the list's remembered record is still the one it showed (#3301).
        final shownId = _selectedId;
        if (shownId != null) {
          ref
              .read(closedPaneRecordProvider.notifier)
              .update((closed) => {...closed, widget.sectionId: shownId});
        }
        // Clear selection, but preserve map view state
        if (_isMapView) {
          context.goInPlace('$currentPath?view=map');
        } else {
          context.goInPlace(currentPath);
        }
      }
    } else {
      // Mobile: Navigate to detail page
      if (itemId != null) {
        final route =
            widget.mobileDetailRoute?.call(itemId) ??
            '/${widget.sectionId}/$itemId';
        _openFullPage(route);
      }
    }
  }

  /// Opens [route] as a page of its own: on top of a pushed list, so Back
  /// returns to it, otherwise with go() as before.
  void _openFullPage(String route) {
    final router = GoRouter.of(context);
    if (isImperativelyPushed(context)) {
      router.push(route);
    } else {
      router.go(route);
    }
  }

  /// Whether the record the pane shows may be left: true at once unless
  /// it holds unsaved work and the diver keeps it.
  Future<bool> _mayLeaveShown() => ref.read(appExitGuardProvider).mayLeave();

  /// Navigate to create mode
  Future<void> _onCreate() async {
    if (!await _mayLeaveShown() || !mounted) return;
    final currentPath = _ownPath;

    if (ResponsiveBreakpoints.isMasterDetail(context) &&
        widget.createBuilder != null) {
      // Desktop with create builder: Use query params
      context.goInPlace('$currentPath?mode=new');
    } else {
      // Mobile or no create builder: Navigate to full page
      _openFullPage(widget.mobileCreateRoute ?? '/${widget.sectionId}/new');
    }
  }

  /// Handle save from edit/create mode - go back to view mode
  void _onSaved(String savedId) {
    final currentPath = _ownPath;
    final key = widget.queryParamKey;
    context.goInPlace('$currentPath?$key=$savedId');
  }

  /// Handle cancel from edit/create mode - go back to previous state
  void _onCancel() {
    final currentPath = _ownPath;
    final selectedId = _selectedId;

    if (selectedId != null) {
      // Was editing - go back to view mode
      final key = widget.queryParamKey;
      context.goInPlace('$currentPath?$key=$selectedId');
    } else {
      // Was creating - go back to summary
      context.goInPlace(currentPath);
    }
  }

  /// Reopens the list's remembered record when this list was built without a
  /// selection in its address, as returning to it from another section does
  /// (#3301). The URL stays the one source of what the pane shows: the
  /// record goes back into it rather than into a second selection state.
  void _restoreRememberedSelection({
    required bool isDesktop,
    required String? selectedId,
  }) {
    if (_restoreSettled) return;
    final remembered = widget.rememberedSelectedId;
    if (remembered == null ||
        !isDesktop ||
        selectedId != null ||
        _query['mode'] != null ||
        _isMapView ||
        isImperativelyPushed(context)) {
      _restoreSettled = true;
      return;
    }
    // Built under a page of its own, or as a hidden training tab: decided
    // once the diver comes back to it, which rebuilds this with the route.
    if (!_isShowing) return;
    // The list has not loaded yet; the next build checks again.
    if (!remembered.hasValue) return;
    _restoreSettled = true;
    final id = remembered.value;
    if (id == null) return;
    if (ref.read(closedPaneRecordProvider)[widget.sectionId] == id) return;
    final path = _ownPath;
    final key = widget.queryParamKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _selectedId != null) return;
      context.goInPlace('$path?$key=$id');
    });
  }

  /// Whether this list is the page on screen: not a list built underneath a
  /// page of its own (a record's page reached with go()), whose address a
  /// restore would rewrite, and not a training tab the diver switched away
  /// from.
  bool get _isShowing {
    final state = GoRouterState.of(context);
    final scopePath = MasterDetailRouteScope.pathOf(context);
    return state.uri.path == (scopePath ?? state.matchedLocation);
  }

  /// Ends the wait for a list that is still loading once the diver scrolls
  /// it: the pane must not open, nor the list move, after they took over.
  bool _onMasterScroll(UserScrollNotification notification) {
    if (notification.direction != ScrollDirection.idle) _restoreSettled = true;
    return false;
  }

  /// A record now shows in the pane, so it is no longer one the diver closed.
  void _forgetClosedPane({required bool isDesktop, required String? shownId}) {
    if (!isDesktop || shownId == null) return;
    if (!ref.read(closedPaneRecordProvider).containsKey(widget.sectionId)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) forgetClosedPane(ref, widget.sectionId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = ResponsiveBreakpoints.isMasterDetail(context);
    final selectedId = _selectedId;
    final mode = _mode;
    _restoreRememberedSelection(isDesktop: isDesktop, selectedId: selectedId);
    _forgetClosedPane(isDesktop: isDesktop, shownId: selectedId);

    // While an edit/create form is actually shown in the detail pane, keep
    // keyboard Tab traversal confined to that pane. Without this, Tab crosses
    // the divider into the master list on the left (issue #444). The list
    // remains clickable and accessible; only Tab traversal is excluded. The
    // master pane's create FAB is hidden for the same span (issue #3174).
    //
    // These conditions mirror _DetailPane._buildContent so the master pane is
    // only excluded when the edit/create builder is genuinely rendered (not,
    // e.g., for `?mode=new` with a null createBuilder, which shows a summary).
    final isEditingDetail =
        (mode == DetailPaneMode.create && widget.createBuilder != null) ||
        (mode == DetailPaneMode.edit &&
            selectedId != null &&
            widget.editBuilder != null);

    // Mirrors _DetailPane._buildContent: the summary shows when no form is
    // rendered and nothing is selected.
    final showsSummary = !isEditingDetail && selectedId == null;

    // A view-only browser adds nothing (issue #4165).
    final createFab = offersLogbookChanges ? widget.floatingActionButton : null;

    if (!isDesktop) {
      // Mobile: Just show the master pane with Scaffold
      return Scaffold(
        body: widget.masterBuilder(context, _onItemSelected, null),
        floatingActionButton: createFab != null
            ? _wrapFabForCreate(createFab)
            : null,
      );
    }

    // Desktop: Split view with a user-resizable master pane
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth =
              (constraints.maxWidth -
                      _kDetailPaneReservedWidth -
                      _kResizeHandleWidth)
                  .clamp(kMasterPaneMinWidth, kMasterPaneMaxWidth);
          final width = ref
              .watch(masterPaneWidthProvider)
              .clamp(kMasterPaneMinWidth, maxWidth);

          return Row(
            children: [
              // Master pane (list), user-resizable
              SizedBox(
                key: const Key('master-detail-master-pane'),
                width: width,
                child: ExcludeFocusTraversal(
                  excluding: isEditingDetail,
                  child: _MasterPane(
                    // Hidden while a form is open: the FAB sits at the
                    // form's bottom edge and reads as its submit button, but
                    // it never saves. It only switches the pane to create
                    // mode, which drops an open edit form's changes
                    // unprompted (issue #3174).
                    floatingActionButton: createFab != null && !isEditingDetail
                        ? _wrapFabForCreate(createFab)
                        : null,
                    // The list's own create buttons hide for the same span
                    // (issue #3192).
                    child: NotificationListener<UserScrollNotification>(
                      onNotification: _onMasterScroll,
                      child: MasterDetailFormScope(
                        isFormOpen: isEditingDetail,
                        // The list's own title goes back to the summary
                        // while the pane shows anything else (#5330).
                        child: MasterDetailSummaryScope(
                          showSummary: showsSummary
                              ? null
                              : () => _onItemSelected(null),
                          child: widget.masterBuilder(
                            context,
                            _onItemSelected,
                            selectedId,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // Draggable divider
              _ResizeHandle(
                onDrag: (delta) {
                  // From the width on screen, not the wanted one, which may
                  // be wider than this window has room for. A drag that
                  // cannot move the divider leaves the wanted width alone.
                  final shown = ref
                      .read(masterPaneWidthProvider)
                      .clamp(kMasterPaneMinWidth, maxWidth);
                  final next = (shown + delta).clamp(
                    kMasterPaneMinWidth,
                    maxWidth,
                  );
                  if (next == shown) return;
                  ref.read(masterPaneWidthProvider.notifier).resize(next);
                },
                onDragEnd: ref.read(masterPaneWidthProvider.notifier).save,
                onReset: ref.read(masterPaneWidthProvider.notifier).reset,
              ),
              // Detail pane (or map view)
              Expanded(
                child: widget.mapBuilder != null && _isMapView
                    ? widget.mapBuilder!(context, selectedId, _onItemSelected)
                    : _DetailPane(
                        selectedId: selectedId,
                        mode: mode,
                        detailBuilder: widget.detailBuilder,
                        summaryBuilder: widget.summaryBuilder,
                        editBuilder: widget.editBuilder,
                        createBuilder: widget.createBuilder,
                        onSaved: _onSaved,
                        onCancel: _onCancel,
                        detailScrollOffset: _detailScrollOffset,
                        onDetailScrollOffsetChanged: (offset) =>
                            _detailScrollOffset = offset,
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Wrap the FAB to use our create handler instead of direct navigation.
  /// If [onFabPressed] is provided, it replaces the default create behavior.
  Widget _wrapFabForCreate(Widget fab) {
    final handler = widget.onFabPressed ?? _onCreate;
    if (fab is MasterDetailCreateFab) return fab.withOnPressed(handler);
    if (fab is FloatingActionButton && !fab.isExtended) {
      return FloatingActionButton(
        onPressed: handler,
        tooltip: fab.tooltip,
        backgroundColor: fab.backgroundColor,
        foregroundColor: fab.foregroundColor,
        child: fab.child,
      );
    }
    // For FloatingActionButton.extended (or other widgets), wrap to intercept
    // taps while preserving the original appearance (icon + label).
    return Semantics(
      button: true,
      label: context.l10n.accessibility_label_createNewItem,
      child: GestureDetector(
        onTap: handler,
        child: AbsorbPointer(child: fab),
      ),
    );
  }
}

/// Draggable divider between the master and detail panes. A double click
/// puts the default width back.
class _ResizeHandle extends StatelessWidget {
  final ValueChanged<double> onDrag;
  final VoidCallback onDragEnd;
  final VoidCallback onReset;

  const _ResizeHandle({
    required this.onDrag,
    required this.onDragEnd,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: context.l10n.accessibility_label_resizeMasterPane,
      // A double click is not something a screen reader can offer.
      customSemanticsActions: {
        CustomSemanticsAction(
          label: context.l10n.accessibility_label_resetMasterPaneWidth,
        ): onReset,
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        child: GestureDetector(
          key: const Key('master-detail-resize-handle'),
          behavior: HitTestBehavior.opaque,
          // The double click makes the drag wait for its slop; counting from
          // the press keeps the divider under the pointer all the same.
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragUpdate: (details) => onDrag(details.delta.dx),
          onHorizontalDragEnd: (_) => onDragEnd(),
          onDoubleTap: onReset,
          child: const SizedBox(
            width: _kResizeHandleWidth,
            child: Center(child: VerticalDivider(width: 1, thickness: 1)),
          ),
        ),
      ),
    );
  }
}

/// Container for the master (list) pane with optional FAB.
class _MasterPane extends StatelessWidget {
  final Widget child;
  final Widget? floatingActionButton;

  const _MasterPane({required this.child, this.floatingActionButton});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        if (floatingActionButton != null)
          Positioned(right: 16, bottom: 16, child: floatingActionButton!),
      ],
    );
  }
}

/// Container for the detail pane with animated transitions.
class _DetailPane extends StatelessWidget {
  final String? selectedId;
  final DetailPaneMode mode;
  final Widget Function(BuildContext context, String itemId) detailBuilder;
  final Widget Function(BuildContext context) summaryBuilder;
  final Widget Function(
    BuildContext context,
    String itemId,
    void Function(String savedId) onSaved,
    VoidCallback onCancel,
  )?
  editBuilder;
  final Widget Function(
    BuildContext context,
    void Function(String savedId) onSaved,
    VoidCallback onCancel,
  )?
  createBuilder;
  final void Function(String savedId) onSaved;
  final VoidCallback onCancel;

  /// Offset to restore into a newly-built detail (see [DetailScrollRetainer]).
  final double detailScrollOffset;

  /// Records the detail pane's latest user-driven scroll offset.
  final ValueChanged<double> onDetailScrollOffsetChanged;

  const _DetailPane({
    required this.selectedId,
    required this.mode,
    required this.detailBuilder,
    required this.summaryBuilder,
    required this.onSaved,
    required this.onCancel,
    required this.detailScrollOffset,
    required this.onDetailScrollOffsetChanged,
    this.editBuilder,
    this.createBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    // Create mode
    if (mode == DetailPaneMode.create && createBuilder != null) {
      return KeyedSubtree(
        key: const ValueKey('create'),
        child: createBuilder!(context, onSaved, onCancel),
      );
    }

    // Edit mode with selected item
    if (mode == DetailPaneMode.edit &&
        selectedId != null &&
        editBuilder != null) {
      return KeyedSubtree(
        key: ValueKey('edit_$selectedId'),
        child: editBuilder!(context, selectedId!, onSaved, onCancel),
      );
    }

    // View mode with selected item.
    //
    // The ValueKey deliberately rebuilds the detail subtree per item so each
    // item gets fresh local state. The DetailScrollRetainer sits inside that
    // per-item subtree and re-applies the pane's scroll offset once the new
    // content has laid out, so switching items keeps the same section in view
    // (compare a section across items without re-scrolling). A detail page
    // opts in by attaching DetailScrollController.maybeOf(context) to its
    // primary scroll view.
    if (selectedId != null) {
      return KeyedSubtree(
        key: ValueKey('detail_$selectedId'),
        child: DetailScrollRetainer(
          initialOffset: detailScrollOffset,
          onOffsetChanged: onDetailScrollOffsetChanged,
          child: detailBuilder(context, selectedId!),
        ),
      );
    }

    // No selection - show summary
    return KeyedSubtree(
      key: const ValueKey('summary'),
      child: summaryBuilder(context),
    );
  }
}
