import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/certifications/presentation/pages/certification_edit_routes.dart';
import 'package:submersion/features/query/presentation/widgets/query_chips_frame.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/widgets/hold_to_edit/hold_to_edit.dart';
import 'package:submersion/shared/widgets/hold_to_edit/open_for_edit.dart';
import 'package:submersion/shared/widgets/entity_list_item.dart';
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
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/entity_table/entity_table_view.dart';
import 'package:submersion/shared/widgets/list_view_mode_toggle.dart';
import 'package:submersion/shared/widgets/master_detail/list_position_restorer.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_form_scope.dart';
import 'package:submersion/shared/widgets/master_detail/remembered_selection.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/features/certifications/domain/constants/certification_field.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_grouping_providers.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_providers.dart';
import 'package:submersion/features/certifications/presentation/utils/certification_grouping.dart';
import 'package:submersion/features/certifications/presentation/widgets/certification_inactive_badge.dart';
import 'package:submersion/features/certifications/domain/services/certification_supersession.dart';
import 'package:submersion/features/certifications/presentation/widgets/certification_sort_sheet.dart';
import 'package:submersion/features/certifications/presentation/widgets/certification_view_switch_selector.dart';
import 'package:submersion/shared/widgets/feature_accent.dart';
import 'package:submersion/shared/widgets/section_header_title.dart';
import 'package:submersion/features/certifications/presentation/certification_title_l10n.dart';
import 'package:submersion/features/certifications/presentation/widgets/certification_attention_filter_bar.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_query_providers.dart';
import 'package:submersion/features/certifications/query/certification_query_entity.dart';
import 'package:submersion/features/query/presentation/widgets/entity_search_action.dart';
import 'package:submersion/features/query/presentation/widgets/entity_search_frame.dart';
import 'package:submersion/features/query/presentation/providers/query_id_set_providers.dart';
import 'package:submersion/features/query/presentation/widgets/query_filter_sheet.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_list_count_provider.dart';
import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_context.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/agency_logo_tile.dart';
import 'package:submersion/shared/widgets/section_title_toggle.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

/// Content widget for the certification list, used in master-detail layout.
class CertificationListContent extends ConsumerStatefulWidget {
  final void Function(String?)? onItemSelected;
  final String? selectedId;
  final bool showAppBar;
  final Widget? floatingActionButton;

  /// Drives bulk selection from outside the list when set.
  ///
  /// In table mode the page's header carries the overflow menu, "Select
  /// items" among it, so the page has to reach the same controller the rows
  /// use. Left null, the list owns its own.
  final SelectionController? selectionController;

  /// Replaces the header's own title, as Training's tab switch does (#3437).
  final SectionHeaderTitle? headerTitle;

  const CertificationListContent({
    super.key,
    this.onItemSelected,
    this.selectedId,
    this.showAppBar = true,
    this.floatingActionButton,
    this.selectionController,
    this.headerTitle,
  });

  @override
  ConsumerState<CertificationListContent> createState() =>
      _CertificationListContentState();
}

class _CertificationListContentState
    extends ConsumerState<CertificationListContent> {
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

  /// Brings the list back to the certification last opened when it is built
  /// again after the diver left it (#3301).
  late final ListPositionRestorer _positionRestorer = ListPositionRestorer(
    controller: _scrollController,
    attempt: _restoreRememberedCertification,
  );

  @override
  void initState() {
    super.initState();
    _positionRestorer.start(ref, filteredCertificationsProvider);
  }

  @override
  void dispose() {
    _positionRestorer.dispose();
    _scrollController.dispose();
    if (_ownsSelection) _selection.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(CertificationListContent oldWidget) {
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

  /// One try at showing the selected certification (one in the address) or,
  /// failing that, the certification last opened, for [_positionRestorer]: true
  /// once there is nothing left to wait for. A list pushed over another page
  /// starts at its top unless its address names one.
  bool _restoreRememberedCertification() {
    if (!mounted) return true;
    return restoreListPosition(
      context,
      items: ref.read(filteredCertificationsProvider),
      selectedId: widget.selectedId,
      rememberedId: ref.read(highlightedCertificationIdProvider),
      idOf: (item) => item.id,
      controller: _scrollController,
      scrollTo: (id) => _scrollToSelectedItem(targetId: id, jump: true),
    );
  }

  /// Scrolls to [targetId], or the selected certification when omitted. [jump]
  /// moves straight there, for a list being restored, which should not visibly
  /// travel from the top.
  void _scrollToSelectedItem({String? targetId, bool jump = false}) {
    final target = targetId ?? widget.selectedId;
    if (target == null || !_scrollController.hasClients) return;
    final items = ref.read(filteredCertificationsProvider).value;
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

  void _handleItemTap(Certification cert) {
    ref.read(highlightedCertificationIdProvider.notifier).state = cert.id;
    forgetClosedPane(ref, RecordListSection.certifications);
    if (widget.onItemSelected != null) {
      _selectionFromList = true;
      widget.onItemSelected!(cert.id);
    } else {
      context.push('/certifications/${cert.id}');
    }
  }

  void _setQuery(QueryNode? query) =>
      ref.read(certificationQueryProvider.notifier).state = query;

  /// The list body with the query's chips above it (#2365) and, while the
  /// home chip's needs-attention scope is on, its indicator (issue #2267).
  Widget _withQueryChips(Widget child) {
    final framed = EntitySearchFrame(
      subject: QuerySubject.certifications,
      root: certificationQueryEntity,
      query: ref.watch(certificationQueryProvider),
      onChanged: _setQuery,
      child: child,
    );
    if (!ref.watch(certificationAttentionFilterProvider)) return framed;
    return Column(
      children: [
        const CertificationAttentionFilterBar(),
        Expanded(child: framed),
      ],
    );
  }

  void _clearAttentionScope() =>
      ref.read(certificationAttentionFilterProvider.notifier).state = false;

  /// Marks [id] as the record last opened, as a tap on its row does, so a
  /// hold that opened it for editing leaves its row marked on return. A
  /// detail pane beside the list already marks its own record: marking the
  /// held one as well would leave two rows marked.
  void _markOpenedForEdit(String id) {
    if (widget.selectedId != null) return;
    ref.read(highlightedCertificationIdProvider.notifier).state = id;
    forgetClosedPane(ref, RecordListSection.certifications);
  }

  @override
  Widget build(BuildContext context) {
    final viewMode = ref.watch(certificationListViewModeProvider);
    final certificationsAsync = ref.watch(filteredCertificationsProvider);

    // Table mode uses a dedicated scaffold with column configuration support.
    if (viewMode == ListViewMode.table) {
      return _buildTableModeScaffold(context, certificationsAsync);
    }

    final sort = ref.watch(certificationSortProvider);

    final visibleCerts = applyCertificationSorting(
      certificationsAsync.value ?? const [],
      sort,
      l10n: context.l10n,
      catalog: context.certificationCatalog,
    );
    final visibleIds = visibleCerts.map((c) => c.id).toList();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _selection.pruneToSettled(
          certificationsAsync,
          (rows) => rows.map((c) => c.id),
        );
      }
    });

    // Built inside the selection listener below so rows re-render as checks
    // change; computing it here would leave the list frozen mid-selection.
    Widget buildContent() {
      return _withQueryChips(
        certificationsAsync.when(
          data: (certifications) {
            final sorted = applyCertificationSorting(
              certifications,
              sort,
              l10n: context.l10n,
              catalog: context.certificationCatalog,
            );
            return sorted.isEmpty
                ? _buildEmptyState(context)
                : _buildCertificationList(context, ref, sorted);
          },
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
                  ? _buildSelectionBar(visibleCerts, SelectionBarShell.pane)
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
          appBar: _pinAppBar(
            selection.isActive
                ? _buildSelectionBar(visibleCerts, SelectionBarShell.appBar)
                : _buildPhoneAppBar(
                    context,
                    actions: [
                      IconButton(
                        icon: const Icon(Icons.wallet),
                        tooltip:
                            context.l10n.certifications_list_tooltip_walletView,
                        onPressed: () => context.push('/certifications/wallet'),
                      ),
                      EntitySearchAction(
                        subject: QuerySubject.certifications,
                        active: ref.watch(certificationQueryProvider) != null,
                        tooltip:
                            context.l10n.certifications_list_tooltip_search,
                      ),
                      IconButton(
                        icon: const Icon(Icons.sort),
                        tooltip: context.l10n.certifications_list_tooltip_sort,
                        onPressed: () => showCertificationSortSheet(
                          context,
                          ref,
                          currentView: CertificationView.list,
                        ),
                      ),
                      QueryFilterAction(
                        provider: certificationQueryProvider,
                        subject: QuerySubject.certifications,
                        root: certificationQueryEntity,
                      ),
                      PopupMenuButton<String>(
                        icon: const Icon(Icons.more_vert),
                        onSelected: (value) {
                          if (value.startsWith('view_')) {
                            final mode = ListViewMode.fromName(
                              value.replaceFirst('view_', ''),
                            );
                            ref
                                .read(settingsProvider.notifier)
                                .setCertificationListViewMode(mode);
                          }
                        },
                        itemBuilder: (context) {
                          final currentMode = ref.read(
                            certificationListViewModeProvider,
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
                                ListViewMode.table,
                              ],
                            ),
                          ];
                        },
                      ),
                    ],
                  ),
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
  /// When embedded inside [TableModeLayout] (showAppBar: false), provides
  /// only the compact app bar and the table content.
  /// Certifications offer no extras beyond the baseline.
  ///
  /// The detail page exposes only edit and delete, so there is no other
  /// single-item action to lift into a bulk one.
  SelectionAppBar _buildSelectionBar(
    List<Certification> certs,
    SelectionBarShell shell,
  ) {
    return SelectionAppBar(
      controller: _selection,
      selectableIds: certs.map((c) => c.id).toList(),
      actions: const [],
      shell: shell,
      onDelete: _confirmAndDelete,
    );
  }

  /// One tap policy for every certification row.
  void _handleRowTap(Certification cert) {
    if (SelectableListScope.isModifierPressed()) {
      _selection.enterImplicit(cert.id);
      return;
    }
    if (_isSelectionMode) {
      _selection.toggle(cert.id);
      return;
    }
    _handleItemTap(cert);
  }

  Future<BulkActionOutcome> _confirmAndDelete() async {
    final ids = _selectedIds.toList();
    if (ids.isEmpty) return BulkActionOutcome.cancelled;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.common_bulkDelete_title(ids.length)),
        content: Text(ctx.l10n.common_bulkDelete_body),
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
    final notifier = ref.read(certificationListNotifierProvider.notifier);
    _selection.exit();
    for (final id in ids) {
      await notifier.deleteCertification(id);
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
    AsyncValue<List<Certification>> certificationsAsync,
  ) {
    final visibleIds = (certificationsAsync.value ?? const <Certification>[])
        .map((c) => c.id)
        .toList();

    // Same pruning the list path does: drop checked certifications that fell
    // out of the visible list, so the count matches what is on screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _selection.pruneToSettled(
          certificationsAsync,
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
          final certifications =
              certificationsAsync.value ?? const <Certification>[];
          // Table mode has no app bar of its own: "Select items" sits in the
          // page header's overflow menu, and the contextual bar opens above
          // the table while selecting.
          return Column(
            children: [
              if (selection.isActive)
                _buildSelectionBar(certifications, SelectionBarShell.pane),
              Expanded(
                child: _withQueryChips(
                  _buildTableView(context, certificationsAsync),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Build the [EntityTableView] for certification table mode.
  Widget _buildTableView(
    BuildContext context,
    AsyncValue<List<Certification>> certificationsAsync,
  ) {
    return certificationsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, s) => _buildErrorState(context, e),
      data: (certifications) {
        if (certifications.isEmpty) {
          return _buildEmptyState(context);
        }
        final config = ref.watch(certificationTableConfigProvider);
        final notifier = ref.read(certificationTableConfigProvider.notifier);
        final units = ref.watch(unitFormatterProvider);
        final superseding = ref.watch(certificationSupersessionProvider);
        final l10n = context.l10n;

        return EntityTableView<Certification, CertificationField>(
          entities: certifications,
          idExtractor: (c) => c.id,
          adapter: CertificationFieldAdapter.withCatalog(
            context.certificationCatalog,
            // An archived or superseded card's status column says so rather
            // than "Expired" (issue #5601).
            inactiveStatus: (c) => certificationActivityLabel(
              l10n,
              certificationActivity(c, superseding),
            ),
          ),
          config: config,
          units: units,
          onSortFieldChanged: notifier.setSortField,
          onResizeColumn: notifier.resizeColumn,
          onHideColumn: notifier.hideColumn,
          onEntityTapDown: (id) {
            ref.read(highlightedCertificationIdProvider.notifier).state = id;
            // The same row again sets no new highlight; the pane is reopened all
            // the same, so it is no longer one the diver emptied (#3301).
            forgetClosedPane(ref, RecordListSection.certifications);
          },
          onEntityTap: (id) {
            if (_isSelectionMode) _selection.toggle(id);
          },
          onEntityDoubleTap: (id) {
            context.push('/certifications/$id');
          },
          selectedIds: _selectedIds,
          isSelectionMode: _isSelectionMode,
          highlightedId: ref.watch(highlightedCertificationIdProvider),
        );
      },
    );
  }

  /// [bar], or [bar] held still by the header's host while Training's tabs
  /// slide, so only the list under it moves (#3465).
  PreferredSizeWidget _pinAppBar(PreferredSizeWidget bar) =>
      widget.headerTitle?.pinAppBar(bar) ?? bar;

  /// The phone app bar: the plain title with its actions beside it, or a
  /// [SectionHeaderTitle] with the actions on a row under it.
  AppBar _buildPhoneAppBar(
    BuildContext context, {
    required List<Widget> actions,
  }) {
    final subtitle = certificationListCountLabel(context, ref);
    final header = widget.headerTitle;
    if (header == null) {
      return AppBar(
        title: FeatureAppBarTitle(
          featureId: 'certifications',
          title: context.l10n.certifications_appBar_title,
          subtitle: subtitle,
        ),
        actions: actions,
      );
    }
    return AppBar(
      titleSpacing: SectionTitleToggle.appBarTitleSpacing,
      toolbarHeight: header.appBarHeight(context, subtitle),
      title: header.build(context, SectionHeaderSlot.appBar, subtitle),
      bottom: sectionHeaderActionsRow(actions),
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
      child: _compactBarRow(
        context,
        icons: [
          IconButton(
            icon: const Icon(Icons.wallet, size: 20),
            tooltip: context.l10n.certifications_list_tooltip_walletView,
            onPressed: () => context.push('/certifications/wallet'),
          ),
          EntitySearchAction(
            subject: QuerySubject.certifications,
            active: ref.watch(certificationQueryProvider) != null,
            tooltip: context.l10n.certifications_list_tooltip_search,
            compact: true,
          ),
          IconButton(
            icon: const Icon(Icons.sort, size: 20),
            tooltip: context.l10n.certifications_list_tooltip_sort,
            onPressed: () => showCertificationSortSheet(
              context,
              ref,
              currentView: CertificationView.list,
            ),
          ),
          QueryFilterAction(
            provider: certificationQueryProvider,
            subject: QuerySubject.certifications,
            root: certificationQueryEntity,
            compact: true,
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
                    .setCertificationListViewMode(mode);
              }
            },
            itemBuilder: (context) {
              final currentMode = ref.read(certificationListViewModeProvider);
              return [
                ...selectItemsMenuEntries(
                  context,
                  onSelect: _selection.enterExplicit,
                ),
                ...ListViewModeToggle.menuItems(
                  context,
                  currentMode: currentMode,
                  modes: const [ListViewMode.detailed, ListViewMode.table],
                ),
              ];
            },
          ),
        ],
      ),
    );
  }

  /// The pane bar's content: the plain title with [icons] beside it, or a
  /// [SectionHeaderTitle] with [icons] on a row under it.
  Widget _compactBarRow(BuildContext context, {required List<Widget> icons}) {
    final subtitle = certificationListCountLabel(context, ref);
    final header = widget.headerTitle;
    if (header != null) {
      return SectionHeaderRows(
        title: header.build(context, SectionHeaderSlot.pane, subtitle),
        titleWidth: header.paneTitleWidth?.call(context),
        actions: icons,
      );
    }
    return Row(
      children: [
        const SizedBox(width: 8),
        // Expanded, and no Spacer: the title must be the row's only flexible
        // child, or Spacer takes half the free space and the leftover half
        // lands after the last icon (see trip_list_content for the detail).
        // This bar felt it worst in the other direction too: halving starved
        // "Certifications" to ~56px and it broke mid-word.
        Expanded(
          child: FeatureAppBarTitle(
            featureId: 'certifications',
            title: context.l10n.certifications_appBar_title,
            subtitle: subtitle,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        ...icons,
      ],
    );
  }

  /// This group's header: fixed strings/colors for a status group, the
  /// agency's own localized name and no dot for an agency group. Never
  /// called for [CertificationGroupBy.none], which renders no groups at all.
  Widget _buildGroupHeader(
    BuildContext context,
    CertificationGroupBy groupBy,
    CertificationGroup group,
  ) {
    if (groupBy == CertificationGroupBy.agency) {
      return _buildSectionHeader(context, group.label, null);
    }
    final (title, color) = switch (group.key) {
      certificationExpiredGroupKey => (
        context.l10n.certifications_list_section_expired,
        Colors.red,
      ),
      certificationExpiringSoonGroupKey => (
        context.l10n.certifications_list_section_expiringSoon,
        Colors.orange,
      ),
      // Archived and superseded cards (issue #5601): no status colour, they
      // no longer warn.
      certificationInactiveGroupKey => (
        context.l10n.certifications_list_section_inactive,
        null,
      ),
      _ => (context.l10n.certifications_list_section_valid, Colors.green),
    };
    return _buildSectionHeader(context, title, color);
  }

  Widget _buildCertificationList(
    BuildContext context,
    WidgetRef ref,
    List<Certification> certifications,
  ) {
    final highlightedId = ref.watch(highlightedCertificationIdProvider);
    final groupBy = ref.watch(certificationGroupByProvider);
    final groups = groupCertificationsFor(
      groupBy,
      certifications,
      l10n: context.l10n,
      catalog: context.certificationCatalog,
      superseding: ref.watch(certificationSupersessionProvider),
    );

    // Display order, which is the order the keyboard cursor walks.
    final ordered = groupBy == CertificationGroupBy.none
        ? certifications
        : [for (final group in groups) ...group.certifications];

    Widget buildTile(Certification cert) => KeyboardListItem(
      navigationKey: cert.id,
      child: HoldToEdit(
        onEdit: _isSelectionMode || cert.id == widget.selectedId
            ? null
            : () => openForEdit(
                context,
                ref,
                '/certifications/${cert.id}',
                onLeave: () => _markOpenedForEdit(cert.id),
              ),
        child: CertificationListTile(
          certification: cert,
          isSelected: widget.selectedId == cert.id || highlightedId == cert.id,
          onTap: () => _handleRowTap(cert),
          isSelectionMode: _isSelectionMode,
          isChecked: _selectedIds.contains(cert.id),
          onCheckChanged: (_) => _selection.toggle(cert.id),
        ),
      ),
    );

    return RefreshIndicator(
      onRefresh: AppHaptics.of(context).refreshing(() async {
        await ref.read(certificationListNotifierProvider.notifier).refresh();
      }),
      child: KeyboardListNavigator(
        keys: [for (final c in ordered) c.id],
        currentKey: widget.selectedId ?? highlightedId,
        onMove: (id) => moveListCursor(
          context,
          canOpen: !_isSelectionMode && widget.onItemSelected != null,
          open: () => _handleRowTap(ordered.firstWhere((c) => c.id == id)),
          highlight: () =>
              ref.read(highlightedCertificationIdProvider.notifier).state = id,
        ),
        onActivate: (id) =>
            _handleRowTap(ordered.firstWhere((c) => c.id == id)),
        child: ListView(
          controller: _scrollController,
          padding: const EdgeInsets.only(bottom: 80),
          children: groupBy == CertificationGroupBy.none
              ? [for (final cert in certifications) buildTile(cert)]
              : [
                  for (final group in groups) ...[
                    _buildGroupHeader(context, groupBy, group),
                    for (final cert in group.certifications) buildTile(cert),
                  ],
                ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title, Color? color) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Row(
        children: [
          // Only a status group has a fixed color to show as a dot; an
          // agency group's header is plain text (#3359).
          if (color != null) ...[
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
          ],
          // Flexible: section titles are localized ("Läuft bald ab",
          // "Verloopt binnenkort") and overflow this Row in a narrow master
          // pane without a flexible child.
          Flexible(
            child: Text(
              title,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    // The needs-attention scope with nothing left in it says so, and offers
    // the way out, rather than reading as an empty logbook.
    if (ref.watch(certificationAttentionFilterProvider)) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.verified_outlined,
                size: 64,
                color: Theme.of(
                  context,
                ).colorScheme.primary.withValues(alpha: 0.5),
              ),
              const SizedBox(height: 16),
              Text(
                context.l10n.certifications_list_needsAttention_empty,
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                context.l10n.certifications_list_needsAttention_emptySubtitle,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: _clearAttentionScope,
                child: Text(context.l10n.certifications_list_filter_clear),
              ),
            ],
          ),
        ),
      );
    }
    // A query that hid every row is not "nothing here yet".
    if (ref.watch(certificationQueryProvider) != null) {
      return QueryNoMatchState(onClear: () => _setQuery(null));
    }
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.card_membership_outlined,
            size: 80,
            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 16),
          Text(
            context.l10n.certifications_list_empty_title,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            context.l10n.certifications_list_empty_subtitle,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          // Hidden beside an open form: it reads as the form's submit button
          // but only reopens the create form (issue #3192).
          if (!MasterDetailFormScope.isFormOpenOf(context)) ...[
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () {
                if (ResponsiveBreakpoints.isMasterDetail(context)) {
                  final routerState = GoRouterState.of(context);
                  context.go('${routerState.uri.path}?mode=new');
                } else {
                  openNewCertification(context);
                }
              },
              icon: const Icon(Icons.add_card),
              label: Text(context.l10n.certifications_list_empty_button),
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
          Text(
            context.l10n.certifications_list_error_loading(error.toString()),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              // An id-set error shows here too: run the query again as well.
              ref.invalidate(entityQueryIdsProvider);
              ref.read(certificationListNotifierProvider.notifier).refresh();
            },
            child: Text(context.l10n.certifications_list_button_retry),
          ),
        ],
      ),
    );
  }
}

/// List item widget for displaying a certification
class CertificationListTile extends ConsumerWidget {
  final Certification certification;
  final bool isSelected;
  final VoidCallback? onTap;
  final bool isSelectionMode;
  final bool isChecked;
  final ValueChanged<bool>? onCheckChanged;

  const CertificationListTile({
    super.key,
    required this.certification,
    this.isSelected = false,
    this.onTap,
    this.isSelectionMode = false,
    this.isChecked = false,
    this.onCheckChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(certificationCatalogSyncProvider);
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final activity = watchCertificationActivity(ref, certification);
    final inactiveLabel = certificationActivityLabel(context.l10n, activity);

    final statusLabel = inactiveLabel != null
        ? ', $inactiveLabel'
        : certification.isExpired
        ? ', Expired'
        : certification.expiresWithin(90)
        ? ', Expiring in ${certification.daysUntilExpiry} days'
        : '';
    final issueDateLabel = certification.issueDate != null
        ? ', issued ${units.formatDate(certification.issueDate)}'
        : '';
    // Only non-null when a custom name owns the title, so the level is spoken
    // exactly once either way.
    final level = certificationSubtitleL10n(
      certification,
      context.l10n,
      catalog: context.certificationCatalog,
    );
    final levelLabel = level != null ? ', $level' : '';

    return EntityListItem(
      color: isSelected
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.5)
          : null,
      // Keep the agency: this label stands in for the whole tile, so dropping
      // it would leave "Open Water" with no issuing agency. The title is
      // derived rather than raw so the agency is not said twice.
      semanticsLabel:
          '${context.certificationCatalog.agency(certification.agency).localizedName(context.l10n)} '
          '${certificationTitleL10n(certification, context.l10n, catalog: context.certificationCatalog)}'
          '$levelLabel$issueDateLabel$statusLabel',
      ownsInk: false,
      child: RecordListChevronOverlay(
        child: ListTile(
          onTap: onTap,
          contentPadding: kRecordListTileContentPadding,
          leading: SelectionLeading(
            isSelectionMode: isSelectionMode,
            isChecked: isChecked,
            onChanged: onCheckChanged,
            child: _buildLeadingIcon(context),
          ),
          title: Text(
            certificationTitleL10n(
              certification,
              context.l10n,
              catalog: context.certificationCatalog,
            ),
          ),
          subtitle: _buildSubtitle(context, units),
          trailing: _buildTrailing(context, activity),
        ),
      ),
    );
  }

  Widget _buildLeadingIcon(BuildContext context) {
    return AgencyLogoTile(
      agency: context.certificationCatalog.agency(certification.agency),
      width: 48,
      height: 48,
      radius: Radii.r8,
      badgeFontSize: 12,
    );
  }

  Widget? _buildSubtitle(BuildContext context, UnitFormatter units) {
    final parts = <String>[];
    // Carries the level too when the title is a custom name, which is the
    // only place the level can show on this tile.
    parts.add(
      certificationCredentialsLineL10n(
        certification,
        context.l10n,
        catalog: context.certificationCatalog,
      ),
    );
    if (certification.issueDate != null) {
      parts.add(units.formatDate(certification.issueDate));
    }
    return Text(parts.join(' - '));
  }

  /// The expiry badge, if any. The chevron is not in this slot: it follows
  /// the badge at the card edge, as in every list (#4639). An archived or
  /// superseded card shows its neutral state instead, never an expiry
  /// (issue #5601).
  Widget? _buildTrailing(BuildContext context, CertificationActivity activity) {
    if (activity != CertificationActivity.active) {
      return CertificationInactiveBadge(activity: activity);
    }
    if (certification.isExpired) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.red.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          context.l10n.certifications_list_tile_expired,
          style: const TextStyle(
            color: Colors.red,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      );
    } else if (certification.expiresWithin(90)) {
      final days = certification.daysUntilExpiry;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.orange.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          context.l10n.certifications_list_tile_expiringDays(days ?? 0),
          style: const TextStyle(
            color: Colors.orange,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      );
    }
    return null;
  }
}
