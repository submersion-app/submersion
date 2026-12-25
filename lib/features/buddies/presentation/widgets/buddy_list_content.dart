import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/buddies/presentation/buddy_field_adapter_l10n.dart';
import 'package:submersion/features/buddies/presentation/editing/buddy_new_sitting.dart';
import 'package:submersion/features/buddies/presentation/pages/buddy_edit_routes.dart';
import 'package:submersion/features/query/presentation/widgets/query_chips_frame.dart';
import 'package:submersion/features/buddies/data/services/contact_photo_loader.dart';
import 'package:submersion/core/services/images/profile_photo_codec.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/widgets/hold_to_edit/hold_to_edit.dart';
import 'package:submersion/shared/widgets/hold_to_edit/open_for_edit.dart';
import 'package:submersion/shared/widgets/logbook_menu.dart';
import 'package:submersion/shared/widgets/master_detail/estimated_row_scroll.dart';
import 'package:submersion/shared/widgets/master_detail/keyboard_list_navigator.dart';
import 'package:submersion/shared/widgets/master_detail/list_position_restorer.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_form_scope.dart';
import 'package:submersion/shared/widgets/master_detail/remembered_selection.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_avatar.dart';
import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/utils/contact_import_support.dart';
import 'package:submersion/shared/selection/bulk_action.dart';
import 'package:submersion/shared/selection/select_items_menu_entries.dart';
import 'package:submersion/shared/selection/selectable_list_scope.dart';
import 'package:submersion/shared/selection/selection_app_bar.dart';
import 'package:submersion/shared/selection/selection_controller.dart';
import 'package:submersion/shared/selection/selection_state.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/shared/widgets/entity_table/entity_table_view.dart';
import 'package:submersion/shared/widgets/list_view_mode_toggle.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/buddies/domain/constants/buddy_field.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/domain/services/buddy_favorite_placement.dart';
import 'package:submersion/features/buddies/domain/services/buddy_list_grouping.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_grouping_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_flat_list.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_grouped_list.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_groups_menu_item.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_list_tile.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_sort_sheet.dart';
import 'package:submersion/features/buddies/presentation/widgets/compact_buddy_list_tile.dart';
import 'package:submersion/features/buddies/presentation/widgets/dense_buddy_list_tile.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/feature_accent.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_query_providers.dart';
import 'package:submersion/features/buddies/query/buddy_query_entity.dart';
import 'package:submersion/features/query/presentation/widgets/entity_search_action.dart';
import 'package:submersion/features/query/presentation/widgets/entity_search_frame.dart';
import 'package:submersion/features/query/presentation/providers/query_id_set_providers.dart';
import 'package:submersion/features/query/presentation/widgets/query_filter_sheet.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_list_count_provider.dart';
import 'package:submersion/features/buddies/presentation/widgets/swap/swap_with_buddy_button.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_context.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';

/// Content widget for the buddy list, used in master-detail layout.
///
/// This widget contains the core list functionality extracted from BuddyListPage.
/// It can be used standalone (mobile) or as the master pane in a split view (desktop).
class BuddyListContent extends ConsumerStatefulWidget {
  /// Callback when an item is selected. Used in master-detail mode.
  final void Function(String?)? onItemSelected;

  /// Currently selected item ID. Used to highlight the selected item.
  final String? selectedId;

  /// Whether to show the app bar. Set to false when used inside MasterDetailScaffold.
  final bool showAppBar;

  /// Optional floating action button to display when showAppBar is true.
  final Widget? floatingActionButton;

  /// Test seam: replaces the native contact picker, which is a static entry
  /// point with no place to inject a fake. Returns the picked contact, or null
  /// when the user cancels. Mirrors [OcrScanPage.pickImageOverride].
  final ContactPickerFn? pickContactOverride;

  /// Test seam: replaces the contacts permission probe, which talks to a
  /// platform channel widget tests cannot answer. Supplying it also opts the
  /// test into the permission branch, which [pickContactOverride] alone skips.
  final ContactAccessProbeFn? ensureAccessOverride;

  /// Test seam: replaces the trip to system settings offered after a
  /// permanently denied permission.
  final VoidCallback? openSettingsOverride;

  /// Drives bulk selection from outside the list when set.
  ///
  /// In table mode the page's header carries the overflow menu, "Select
  /// items" among it, so the page has to reach the same controller the rows
  /// use. Left null, the list owns its own.
  final SelectionController? selectionController;

  const BuddyListContent({
    super.key,
    this.onItemSelected,
    this.selectedId,
    this.showAppBar = true,
    this.floatingActionButton,
    @visibleForTesting this.pickContactOverride,
    @visibleForTesting this.ensureAccessOverride,
    @visibleForTesting this.openSettingsOverride,
    this.selectionController,
  });

  @override
  ConsumerState<BuddyListContent> createState() => _BuddyListContentState();
}

class _BuddyListContentState extends ConsumerState<BuddyListContent> {
  final ScrollController _scrollController = ScrollController();
  String? _lastScrolledToId;
  bool _selectionFromList = false;

  /// Brings the list back to the buddy last opened when it is built again
  /// after the diver left it (#3301).
  late final ListPositionRestorer _positionRestorer = ListPositionRestorer(
    controller: _scrollController,
    attempt: _restoreRememberedBuddy,
  );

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
  BuddyMergeSnapshot? _mergeSnapshot;

  /// Who sits among the favourites, held while the list shows so a row
  /// whose favourite changes stays where it is (issue #6081).
  BuddyFavoritePlacement _placement = const BuddyFavoritePlacement();

  /// What [_placement] was made under: the diver putting the list in another
  /// order places everyone afresh.
  Object? _placedUnder;

  /// [buddies] with the favourites split off, each part in [sort] order, as
  /// the list draws them.
  ({List<BuddyWithDiveCount> favorites, List<BuddyWithDiveCount> others})
  _placed(List<BuddyWithDiveCount> buddies, SortState<BuddySortField> sort) =>
      pinFavoriteBuddiesToTop(
        buddies,
        sort,
        placedFirst: _placement.isPlacedFirst,
      );

  /// Whether the list shows, rather than sitting under another page.
  bool _showing = true;

  /// Places every buddy by the favourite it has now, as the diver asked for
  /// the list again.
  void _placeAfresh() {
    if (mounted) setState(() => _placement = const BuddyFavoritePlacement());
  }

  @override
  void initState() {
    super.initState();
    _positionRestorer.start(ref, filteredBuddiesWithDiveCountProvider);
  }

  /// Places everyone afresh when the diver comes back to a list that another
  /// page covered. An overlay builds a covered page with its tickers off, so
  /// this holds for any page and any way back: the push's own future ends
  /// only on a pop, not on a tap in the navigation bar.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final showing = TickerMode.valuesOf(context).enabled;
    if (showing && !_showing) _placement = const BuddyFavoritePlacement();
    _showing = showing;
  }

  @override
  void dispose() {
    _positionRestorer.dispose();
    _scrollController.dispose();
    if (_ownsSelection) _selection.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(BuddyListContent oldWidget) {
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

  /// One try at showing the selected buddy (one in the address) or, failing
  /// that, the buddy last opened, for [_positionRestorer]: true once there
  /// is nothing left to wait for. A list pushed over another page starts at
  /// its top unless its address names one.
  bool _restoreRememberedBuddy() {
    if (!mounted) return true;
    return restoreListPosition(
      context,
      items: ref.read(filteredBuddiesWithDiveCountProvider),
      selectedId: widget.selectedId,
      rememberedId: ref.read(highlightedBuddyIdProvider),
      idOf: (item) => item.buddy.id,
      controller: _scrollController,
      scrollTo: (id) => _scrollToSelectedItem(targetId: id, jump: true),
    );
  }

  /// Scrolls to [targetId], or the selected buddy when omitted. [jump] moves
  /// straight there, for a list being restored, which should not visibly
  /// travel from the top.
  void _scrollToSelectedItem({String? targetId, bool jump = false}) {
    final target = targetId ?? widget.selectedId;
    if (target == null || !_scrollController.hasClients) return;
    final items = ref.read(filteredBuddiesWithDiveCountProvider).value;
    if (items == null) return;
    var index = items.indexWhere((item) => item.buddy.id == target);
    if (index < 0) return;
    var rowCount = items.length;
    // The table draws the buddies as stored; the list pins favourites under
    // a heading (issue #6081), and grouped (issue #5814) headers, repeats
    // and folds move the row.
    if (ref.read(buddyListViewModeProvider) != ListViewMode.table) {
      final (:favorites, :others) = _placed(items, ref.read(buddySortProvider));
      final drawn = [...favorites, ...others];
      final grouped = groupedScrollTarget(
        ref,
        drawn,
        target,
        filtered: ref.read(buddyQueryProvider) != null,
      );
      (index, rowCount) = grouped == null
          ? (drawn.indexWhere((b) => b.buddy.id == target), drawn.length)
          : (grouped.index, grouped.count);
    }
    _lastScrolledToId = target;
    scrollToEstimatedRow(
      _scrollController,
      index: index,
      rowCount: rowCount,
      jump: jump,
    );
  }

  void _handleItemTap(Buddy buddy) {
    if (_isSelectionMode) {
      _toggleSelection(buddy.id);
      return;
    }

    ref.read(highlightedBuddyIdProvider.notifier).state = buddy.id;
    forgetClosedPane(ref, RecordListSection.buddies);

    if (widget.onItemSelected != null) {
      _selectionFromList = true;
      widget.onItemSelected!(buddy.id);
    } else {
      context.push('/buddies/${buddy.id}');
    }
  }

  /// Enter selection mode implicitly, from a modifier-click, checking [id].
  ///
  /// Clearing the highlight keeps the detail pane from arguing with the bulk
  /// selection about what the row means: a row left highlighted but unchecked
  /// reads as selected while no bulk action would touch it.
  ///
  /// The Select controls route to [SelectionController.enterExplicit] directly
  /// -- they have no row to check -- so this helper only ever serves the
  /// implicit path, which since the removal of long-press entry means
  /// modifier-click alone.
  void _enterImplicitSelection(String id, {String? seedId}) {
    ref.read(highlightedBuddyIdProvider.notifier).state = null;
    _selection.enterImplicit(id, seedId: seedId);
  }

  void _exitSelectionMode() => _selection.exit();

  void _toggleSelection(String id) => _selection.toggle(id);

  /// Select the contiguous span from the anchor buddy to [targetId].
  ///
  /// With no anchor yet, the highlighted row is the origin, matching Finder.
  void _selectRangeTo(String targetId, List<String> orderedIds) {
    _selection.extendTo(
      targetId,
      orderedIds,
      fallbackAnchorId: ref.read(highlightedBuddyIdProvider),
    );
  }

  /// Cmd/Ctrl-click [id], carrying the highlighted buddy into the selection.
  ///
  /// Outside selection mode the highlighted row is what the user sees as
  /// selected, so a modifier-click adds to it rather than replacing it. A
  /// highlight that filtering has pushed out of [orderedIds] is ignored, so
  /// the count can never include a buddy that is not on screen.
  void _modifierTap(String id, List<String> orderedIds) {
    final highlighted = ref.read(highlightedBuddyIdProvider);
    _enterImplicitSelection(
      id,
      seedId: highlighted != null && orderedIds.contains(highlighted)
          ? highlighted
          : null,
    );
  }

  /// One tap policy for every buddy row, in every view mode.
  ///
  /// A held modifier turns a tap into an implicit entry -- the one path that
  /// still evaporates at zero checked, since touch has no gesture entry left.
  /// Shift extends from the anchor, falling back to the highlighted row.
  void _handleRowTap(
    String id,
    List<BuddyWithDiveCount> buddies, {
    String? section,
  }) {
    // Grouped (issue #5814): a range follows the order on screen, inside
    // the section of the row clicked.
    final orderedIds =
        (ref.read(buddyListViewModeProvider) == ListViewMode.table
            ? null
            : groupedVisibleOrder(
                ref,
                buddies,
                filtered: ref.read(buddyQueryProvider) != null,
                preferSection: section,
              )) ??
        buddies.map((b) => b.buddy.id).toList();
    if (SelectableListScope.isShiftPressed()) {
      _selectRangeTo(id, orderedIds);
      return;
    }
    if (SelectableListScope.isModifierPressed()) {
      _modifierTap(id, orderedIds);
      return;
    }
    if (_isSelectionMode) {
      _selection.toggle(id);
      return;
    }
    final index = buddies.indexWhere((b) => b.buddy.id == id);
    if (index < 0) return;
    _handleItemTap(buddies[index].buddy);
  }

  Future<BulkActionOutcome> _startMerge() async {
    final selectedCount = _selectedIds.length;
    final result = await context.push<BuddyMergeResult>(
      '/buddies/merge',
      extra: _selectedIds.toList(),
    );

    if (result == null) return BulkActionOutcome.cancelled;
    if (!mounted) return BulkActionOutcome.completed;

    _mergeSnapshot = result.snapshot;
    final mergedId = result.survivorId;
    final scaffoldMessenger = ScaffoldMessenger.of(context);

    _selection.exit();

    if (widget.onItemSelected != null) {
      _selectionFromList = true;
      widget.onItemSelected!(mergedId);
    }

    if (_mergeSnapshot != null && mounted) {
      scaffoldMessenger.clearSnackBars();
      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.buddies_list_merge_snackbar(selectedCount),
          ),
          duration: const Duration(seconds: 5),
          showCloseIcon: true,
          persist: false,
          action: SnackBarAction(
            label: context.l10n.buddies_list_merge_undo,
            onPressed: () async {
              if (_mergeSnapshot != null) {
                await ref
                    .read(buddyListNotifierProvider.notifier)
                    .undoMerge(_mergeSnapshot!);
                _mergeSnapshot = null;
                if (mounted) {
                  scaffoldMessenger.showSnackBar(
                    SnackBar(
                      content: Text(context.l10n.buddies_list_merge_restored),
                      duration: const Duration(seconds: 2),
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

  Future<BulkActionOutcome> _confirmAndDelete() async {
    final count = _selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.buddies_list_bulkDelete_title),
        content: Text(context.l10n.buddies_list_bulkDelete_content(count)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.buddies_list_bulkDelete_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(context.l10n.buddies_list_bulkDelete_confirm),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final scaffoldMessenger = ScaffoldMessenger.of(context);
      final idsToDelete = _selectedIds.toList();
      _exitSelectionMode();

      await ref
          .read(buddyListNotifierProvider.notifier)
          .bulkDeleteBuddies(idsToDelete);

      if (mounted) {
        scaffoldMessenger.clearSnackBars();
        scaffoldMessenger.showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.buddies_list_bulkDelete_snackbar(idsToDelete.length),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
      return BulkActionOutcome.completed;
    }
    return BulkActionOutcome.cancelled;
  }

  Future<void> _importFromContacts(BuildContext context) async {
    // An injected picker implies support: the test host is a desktop, where
    // the real guard would short-circuit before any of the logic below.
    if (widget.pickContactOverride == null && !isContactImportSupported) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.buddies_message_contactImportUnavailable,
            ),
          ),
        );
      }
      return;
    }

    try {
      // Only Android needs a permission here. The native picker itself is
      // permissionless on both platforms, and asking it for properties always
      // works on iOS, so the iOS build never shows an address-book prompt.
      //
      // An injected picker on its own skips the check, because the test host
      // is a desktop where the real probe would short-circuit anyway. A test
      // that wants the permission branch injects the probe as well.
      final override = widget.pickContactOverride;
      final ensureAccess = widget.ensureAccessOverride;
      if (override == null || ensureAccess != null) {
        final allowed = await ensureContactAccessOrExplain(
          context,
          deniedMessage: context.l10n.buddies_message_contactPermissionRequired,
          ensureAccessOverride: ensureAccess,
          openSettingsOverride: widget.openSettingsOverride,
        );
        if (!allowed) return;
      }

      // One call: flutter_contacts 2.3.1's picker returns the contact with the
      // requested properties already populated, so there is no follow-up get.
      final fullContact = override != null
          ? await override()
          : await FlutterContacts.native.showPicker(
              properties: {
                ContactProperty.name,
                ContactProperty.email,
                ContactProperty.phone,
                ...contactPhotoProperties,
              },
            );
      if (fullContact == null) return;

      final name = fullContact.displayName;
      final email = fullContact.emails.isNotEmpty
          ? fullContact.emails.first.address
          : null;
      final phone = fullContact.phones.isNotEmpty
          ? fullContact.phones.first.number
          : null;

      // Centered automatically with no crop dialog: the user is mid-import and
      // did not ask to frame a photo. They can adjust it afterwards on the
      // buddy's page.
      final rawPhoto =
          fullContact.photo?.fullSize ?? fullContact.photo?.thumbnail;
      Uint8List? photo;
      if (rawPhoto != null) {
        // No declaredName: the address book gives no filename and a contact
        // photo is not guaranteed to be JPEG. Null makes the codec probe the
        // actual bytes rather than try a made-up extension first.
        final encoded = await encodeStoredImage(
          ImageEncodeRequest.fromBytes(
            bytes: rawPhoto,
            spec: ImageEncodeSpec.avatar,
          ),
        );
        if (encoded.outcome == ImageEncodeOutcome.encoded) {
          photo = encoded.bytes;
        }
      }

      if (context.mounted) {
        // One push for every layout. `/buddies/new` declares
        // parentNavigatorKey: rootNavigatorKey so it renders in the foreground
        // rather than under the shell, which is why the old master-detail
        // special case was not just buggy (it carried no data, so an iPad in
        // landscape landed on a blank form) but unnecessary.
        openNewBuddy(
          context,
          seed: NewBuddySeed(
            name: name,
            email: email,
            phone: phone,
            photo: photo,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.buddies_message_errorImportingContact(e.toString()),
            ),
          ),
        );
      }
    }
  }

  void _setQuery(QueryNode? query) =>
      ref.read(buddyQueryProvider.notifier).state = query;

  /// The list body with the query's chips above it (#2365).
  Widget _withQueryChips(Widget child) => EntitySearchFrame(
    subject: QuerySubject.buddies,
    root: buddyQueryEntity,
    query: ref.watch(buddyQueryProvider),
    onChanged: _setQuery,
    child: child,
  );

  /// Marks [id] as the record last opened, as a tap on its row does, so a
  /// hold that opened it for editing leaves its row marked on return. A
  /// detail pane beside the list already marks its own record: marking the
  /// held one as well would leave two rows marked.
  void _markOpenedForEdit(String id) {
    if (widget.selectedId != null) return;
    ref.read(highlightedBuddyIdProvider.notifier).state = id;
    forgetClosedPane(ref, RecordListSection.buddies);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(certificationCatalogSyncProvider);
    final viewMode = ref.watch(buddyListViewModeProvider);
    final buddiesAsync = ref.watch(filteredBuddiesWithDiveCountProvider);

    // Table mode uses a dedicated scaffold with column configuration support.
    if (viewMode == ListViewMode.table) {
      _placement = const BuddyFavoritePlacement();
      return _buildTableModeScaffold(context, buddiesAsync);
    }

    final sort = ref.watch(buddySortProvider);
    final order = (
      sort,
      ref.watch(buddyGroupByProvider),
      ref.watch(buddyQueryProvider),
    );
    if (order != _placedUnder) {
      _placedUnder = order;
      _placement = const BuddyFavoritePlacement();
    }
    // Rows still loading may be older than a favourite just set on a page
    // over the list, so they place no one.
    if (!buddiesAsync.isLoading) {
      _placement = _placement.seeing([
        for (final b in buddiesAsync.value ?? const <BuddyWithDiveCount>[])
          b.buddy,
      ]);
    }

    // Built inside the selection listener below so rows re-render as checks
    // change; computing it here would leave the list frozen mid-selection.
    Widget buildContent() {
      return _withQueryChips(
        buddiesAsync.when(
          data: (buddies) {
            // Favorites are pinned to the top regardless of the chosen sort
            // field (issue #1336), matching the "Add buddy" picker sheet.
            final (:favorites, :others) = _placed(buddies, sort);
            return buddies.isEmpty
                ? _buildEmptyState(context)
                : _buildBuddyList(context, ref, favorites, others);
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stack) => _buildErrorState(context, error),
        ),
      );
    }

    final loadedBuddies = buddiesAsync.value ?? const <BuddyWithDiveCount>[];
    final visibleIds = loadedBuddies.map((b) => b.buddy.id).toList();

    // Drop checked buddies that fell out of the visible list, so the count
    // always matches what is on screen. pruneToSettled is a no-op when nothing
    // changed, which keeps this off a rebuild loop.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _selection.pruneToSettled(
          buddiesAsync,
          (rows) => rows.map((b) => b.buddy.id),
        );
      }
    });

    if (!widget.showAppBar) {
      return SelectableListScope(
        controller: _selection,
        selectableIds: visibleIds,
        child: ValueListenableBuilder<SelectionState>(
          valueListenable: _selection,
          builder: (context, selection, _) => Column(
            children: [
              selection.isActive
                  ? _buildCompactSelectionAppBar(context, loadedBuddies)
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
              ? _buildSelectionAppBar(loadedBuddies)
              : AppBar(
                  title: FeatureAppBarTitle(
                    featureId: 'buddies',
                    title: context.l10n.buddies_title,
                    subtitle: buddyListCountLabel(context, ref),
                  ),
                  actions: [
                    const SwapWithBuddyButton(),
                    EntitySearchAction(
                      subject: QuerySubject.buddies,
                      active: ref.watch(buddyQueryProvider) != null,
                      tooltip: context.l10n.buddies_action_search,
                    ),
                    IconButton(
                      icon: const Icon(Icons.sort),
                      tooltip: context.l10n.buddies_action_sort,
                      onPressed: () => _showSortSheet(context),
                    ),
                    QueryFilterAction(
                      provider: buddyQueryProvider,
                      subject: QuerySubject.buddies,
                      root: buddyQueryEntity,
                    ),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert),
                      tooltip: context.l10n.buddies_action_moreOptions,
                      onSelected: (value) {
                        if (value == manageBuddyGroupsMenuValue) {
                          openBuddyGroups(context);
                        } else if (value == 'import') {
                          _importFromContacts(context);
                        } else if (value.startsWith('view_')) {
                          final mode = ListViewMode.fromName(
                            value.replaceFirst('view_', ''),
                          );
                          ref
                              .read(settingsProvider.notifier)
                              .setBuddyListViewMode(mode);
                        }
                      },
                      itemBuilder: (context) {
                        final currentMode = ref.read(buddyListViewModeProvider);
                        return logbookMenuEntries(
                          [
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
                            manageBuddyGroupsMenuItem(context),
                            PopupMenuItem(
                              value: 'import',
                              child: ListTile(
                                leading: const Icon(Icons.contacts),
                                title: Text(
                                  context
                                      .l10n
                                      .buddies_action_importFromContacts,
                                ),
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                          ],
                          changing: const {
                            'import',
                            manageBuddyGroupsMenuValue,
                          },
                        );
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

  /// Build the full scaffold/layout for table mode.
  ///
  /// When embedded inside [TableModeLayout] (showAppBar: false), the outer
  /// TableModeLayout already provides the AppBar, so we only show the table
  /// content (plus selection bar when in selection mode).
  Widget _buildTableModeScaffold(
    BuildContext context,
    AsyncValue<List<BuddyWithDiveCount>> buddiesAsync,
  ) {
    final loadedBuddies = buddiesAsync.value ?? const <BuddyWithDiveCount>[];
    final visibleIds = loadedBuddies.map((b) => b.buddy.id).toList();

    // Same pruning the list path does: drop checked buddies that fell out of
    // the visible list, so the count always matches what is on screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _selection.pruneToSettled(
          buddiesAsync,
          (rows) => rows.map((b) => b.buddy.id),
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
          final tableContent = _withQueryChips(
            _buildTableView(context, buddiesAsync),
          );

          // Table mode has no app bar of its own: "Select items" sits in the
          // page header's overflow menu, and the contextual bar opens above
          // the table while selecting.
          return Column(
            children: [
              if (selection.isActive)
                _buildCompactSelectionAppBar(context, loadedBuddies),
              Expanded(child: tableContent),
            ],
          );
        },
      ),
    );
  }

  /// Build the [EntityTableView] for buddy table mode.
  Widget _buildTableView(
    BuildContext context,
    AsyncValue<List<BuddyWithDiveCount>> buddiesAsync,
  ) {
    return buddiesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, s) => _buildErrorState(context, e),
      data: (buddies) {
        if (buddies.isEmpty) {
          return _buildEmptyState(context);
        }
        final config = ref.watch(buddyTableConfigProvider);
        final notifier = ref.read(buddyTableConfigProvider.notifier);
        final units = ref.watch(unitFormatterProvider);

        return EntityTableView<BuddyWithCount, BuddyField>(
          entities: buddies,
          idExtractor: (b) => b.buddy.id,
          adapter: localizedBuddyFieldAdapter(
            context.certificationCatalog,
            context.l10n,
          ),
          config: config,
          units: units,
          // A photo is not a sortable text value, so it rides in the row's
          // leading slot rather than joining BuddyField, which also avoids the
          // saved-layout breakage that renaming that enum causes.
          leadingBuilder: (entry) => ProfileAvatar(
            photo: entry.buddy.photo,
            initials: entry.buddy.initials,
            radius: 14,
          ),
          onSortFieldChanged: notifier.setSortField,
          onResizeColumn: notifier.resizeColumn,
          onHideColumn: notifier.hideColumn,
          onEntityTapDown: (id) {
            // Rows carry a double-tap, so onEntityTap only resolves after the
            // double-tap timer -- long after this fires. A modified click is a
            // selection gesture, not a navigation one: moving the highlight
            // here would overwrite the very anchor the shift-click is about to
            // extend from.
            if (_isSelectionMode ||
                SelectableListScope.isShiftPressed() ||
                SelectableListScope.isModifierPressed()) {
              return;
            }
            ref.read(highlightedBuddyIdProvider.notifier).state = id;
            // The same row again sets no new highlight; the pane is reopened all
            // the same, so it is no longer one the diver emptied (#3301).
            forgetClosedPane(ref, RecordListSection.buddies);
          },
          onEntityTap: (id) {
            // Table mode honours modifier and shift clicks too, so selection
            // works the same way as in the list view modes.
            final orderedIds = buddies.map((b) => b.buddy.id).toList();
            if (SelectableListScope.isShiftPressed()) {
              _selectRangeTo(id, orderedIds);
            } else if (SelectableListScope.isModifierPressed()) {
              _modifierTap(id, orderedIds);
            } else if (_isSelectionMode) {
              _toggleSelection(id);
            }
          },
          onEntityDoubleTap: (id) {
            if (_isSelectionMode) return;
            context.push('/buddies/$id');
          },
          selectedIds: _selectedIds,
          isSelectionMode: _isSelectionMode,
          highlightedId: ref.watch(highlightedBuddyIdProvider),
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
          Expanded(
            child: FeatureAppBarTitle(
              featureId: 'buddies',
              title: context.l10n.buddies_title,
              subtitle: buddyListCountLabel(context, ref),
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          const SwapWithBuddyButton(iconSize: 20),
          EntitySearchAction(
            subject: QuerySubject.buddies,
            active: ref.watch(buddyQueryProvider) != null,
            tooltip: context.l10n.buddies_action_search,
            compact: true,
          ),
          IconButton(
            icon: const Icon(Icons.sort, size: 20),
            tooltip: context.l10n.buddies_action_sort,
            onPressed: () => _showSortSheet(context),
          ),
          QueryFilterAction(
            provider: buddyQueryProvider,
            subject: QuerySubject.buddies,
            root: buddyQueryEntity,
            compact: true,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, size: 20),
            tooltip: context.l10n.buddies_action_moreOptions,
            onSelected: (value) {
              if (value == manageBuddyGroupsMenuValue) {
                openBuddyGroups(context);
              } else if (value == 'import') {
                _importFromContacts(context);
              } else if (value.startsWith('view_')) {
                final mode = ListViewMode.fromName(
                  value.replaceFirst('view_', ''),
                );
                ref.read(settingsProvider.notifier).setBuddyListViewMode(mode);
              }
            },
            itemBuilder: (context) {
              final currentMode = ref.read(buddyListViewModeProvider);
              return logbookMenuEntries(
                [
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
                  manageBuddyGroupsMenuItem(context),
                  PopupMenuItem(
                    value: 'import',
                    child: ListTile(
                      leading: const Icon(Icons.contacts),
                      title: Text(
                        context.l10n.buddies_action_importFromContacts,
                      ),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
                changing: const {'import', manageBuddyGroupsMenuValue},
              );
            },
          ),
        ],
      ),
    );
  }

  /// Buddy-specific extras. Select-all, deselect-all and delete are supplied
  /// by SelectionAppBar. Computed once and shared by both shells so the pane
  /// cannot drift from the full-width bar.
  List<BulkAction> _bulkActions(List<BuddyWithDiveCount> buddies) {
    return [
      BulkAction(
        id: 'merge',
        icon: Icons.merge_type,
        label: context.l10n.buddies_list_selection_mergeTooltip,
        minCount: 2,
        onInvoke: _startMerge,
      ),
      _favoriteAction(buddies),
    ];
  }

  /// Makes every checked buddy a favourite, or none once all of them are
  /// (issue #6081).
  BulkAction _favoriteAction(List<BuddyWithDiveCount> buddies) {
    final checked = buddies.where((b) => _selectedIds.contains(b.buddy.id));
    final remove =
        checked.isNotEmpty && checked.every((b) => b.buddy.isFavorite);
    return BulkAction(
      id: 'favorite',
      icon: remove ? Icons.star_border : Icons.star,
      label: remove
          ? context.l10n.diveLog_detail_tooltip_removeFromFavorites
          : context.l10n.diveLog_detail_tooltip_addToFavorites,
      onInvoke: () => _setCheckedFavorite(!remove),
    );
  }

  Future<BulkActionOutcome> _setCheckedFavorite(bool favorite) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = context.l10n.recordEdit_saveFailed;
    try {
      await ref
          .read(buddyListNotifierProvider.notifier)
          .setFavorites(_selectedIds.toList(), favorite);
      return BulkActionOutcome.completed;
    } catch (e, stackTrace) {
      LoggerService.forClass(
        BuddyListContent,
      ).error('Failed to set favourites', error: e, stackTrace: stackTrace);
      messenger.showSnackBar(SnackBar(content: Text(failed)));
      return BulkActionOutcome.failed;
    }
  }

  /// Contextual bar for the master pane, which is too narrow for every icon.
  Widget _buildCompactSelectionAppBar(
    BuildContext context,
    List<BuddyWithDiveCount> buddies,
  ) {
    return SelectionAppBar(
      controller: _selection,
      selectableIds: buddies.map((b) => b.buddy.id).toList(),
      actions: _bulkActions(buddies),
      shell: SelectionBarShell.pane,
      maxInlineActions: 1,
      onDelete: _confirmAndDelete,
    );
  }

  /// Contextual bar for the full-width standalone layout.
  SelectionAppBar _buildSelectionAppBar(List<BuddyWithDiveCount> buddies) {
    return SelectionAppBar(
      controller: _selection,
      selectableIds: buddies.map((b) => b.buddy.id).toList(),
      actions: _bulkActions(buddies),
      shell: SelectionBarShell.appBar,
      onDelete: _confirmAndDelete,
    );
  }

  void _showSortSheet(BuildContext context) => showBuddySortSheet(context, ref);

  Widget _buildBuddyList(
    BuildContext context,
    WidgetRef ref,
    List<BuddyWithDiveCount> favorites,
    List<BuddyWithDiveCount> others,
  ) {
    final buddies = [...favorites, ...others];
    final refresh = AppHaptics.of(context).refreshing(() async {
      _placeAfresh();
      ref.invalidate(allBuddiesWithDiveCountProvider);
    });
    void move(String id) => moveListCursor(
      context,
      canOpen: !_isSelectionMode && widget.onItemSelected != null,
      open: () => _handleRowTap(id, buddies),
      highlight: () => ref.read(highlightedBuddyIdProvider.notifier).state = id,
    );
    final currentId =
        widget.selectedId ?? ref.watch(highlightedBuddyIdProvider);
    // Grouped by buddy group or tag (issue #5814); table mode stays flat.
    if (ref.watch(buddyGroupByProvider) != BuddyGroupBy.none &&
        ref.watch(buddyListViewModeProvider) != ListViewMode.table) {
      return BuddyGroupedList(
        sorted: buddies,
        tileBuilder: (context, entry, section) =>
            _buildTile(context, ref, entry, buddies, section: section),
        currentBuddyId: currentId,
        onMove: move,
        onActivate: (id, section) =>
            _handleRowTap(id, buddies, section: section),
        onRefresh: refresh,
        controller: _scrollController,
        filtered: ref.watch(buddyQueryProvider) != null,
      );
    }
    return BuddyFlatList(
      favorites: favorites,
      others: others,
      tileBuilder: (context, entry) => _buildTile(context, ref, entry, buddies),
      currentBuddyId: currentId,
      onMove: move,
      onActivate: (id) => _handleRowTap(id, buddies),
      onRefresh: refresh,
      controller: _scrollController,
    );
  }

  /// One buddy's row in the list's current view mode; [section] is the
  /// grouped list's section the row sits in.
  Widget _buildTile(
    BuildContext context,
    WidgetRef ref,
    BuddyWithDiveCount buddyWithCount,
    List<BuddyWithDiveCount> buddies, {
    String? section,
  }) {
    final buddy = buddyWithCount.buddy;
    void tap() => _handleRowTap(buddy.id, buddies, section: section);
    final highlightedId = ref.watch(highlightedBuddyIdProvider);
    final isHighlighted = highlightedId == buddy.id;
    final isSelected = widget.selectedId == buddy.id || isHighlighted;
    final isChecked = _selectedIds.contains(buddy.id);
    final tile = switch (ref.watch(buddyListViewModeProvider)) {
      ListViewMode.detailed => BuddyListTile(
        entry: buddyWithCount,
        isSelected: isSelected,
        isChecked: isChecked,
        isSelectionMode: _isSelectionMode,
        onTap: tap,
      ),
      ListViewMode.compact => CompactBuddyListTile(
        entry: buddyWithCount,
        isSelectionMode: _isSelectionMode,
        isSelected: isChecked,
        isHighlighted: !_isSelectionMode && isHighlighted,
        onTap: tap,
      ),
      ListViewMode.dense || ListViewMode.table => DenseBuddyListTile(
        buddy: buddy,
        diveCount: buddyWithCount.diveCount,
        isChecked: isChecked,
        isHighlighted: !_isSelectionMode && isHighlighted,
        isSelectionMode: _isSelectionMode,
        onTap: tap,
      ),
    };
    return HoldToEdit(
      onEdit: _isSelectionMode || buddy.id == widget.selectedId
          ? null
          : () => openForEdit(
              context,
              ref,
              '/buddies/${buddy.id}',
              onLeave: () => _markOpenedForEdit(buddy.id),
            ),
      child: tile,
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    // A query that hid every buddy is not "no buddies yet".
    if (ref.watch(buddyQueryProvider) != null) {
      return QueryNoMatchState(onClear: () => _setQuery(null));
    }
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.people_outline,
            size: 80,
            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 16),
          Text(
            context.l10n.buddies_empty_title,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            context.l10n.buddies_empty_subtitle,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          // Hidden beside an open form: it reads as the form's submit button
          // but only reopens the create form (issue #3192).
          if (!MasterDetailFormScope.hidesCreateOf(context)) ...[
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () {
                if (ResponsiveBreakpoints.isMasterDetail(context)) {
                  final routerState = GoRouterState.of(context);
                  context.go('${routerState.uri.path}?mode=new');
                } else {
                  openNewBuddy(context);
                }
              },
              icon: const Icon(Icons.person_add),
              label: Text(context.l10n.buddies_action_addFirst),
            ),
          ],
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
          Text(context.l10n.buddies_error_loading(error.toString())),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              // An id-set error shows here too: run the query again as well.
              ref.invalidate(entityQueryIdsProvider);
              ref.invalidate(allBuddiesWithDiveCountProvider);
            },
            child: Text(context.l10n.buddies_action_retry),
          ),
        ],
      ),
    );
  }
}
