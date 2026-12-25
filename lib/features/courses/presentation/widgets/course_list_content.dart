import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/courses/presentation/pages/course_edit_routes.dart';
import 'package:submersion/features/query/presentation/widgets/query_chips_frame.dart';
import 'package:submersion/core/constants/sort_options_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/widgets/hold_to_edit/hold_to_edit.dart';
import 'package:submersion/shared/widgets/hold_to_edit/open_for_edit.dart';
import 'package:submersion/shared/widgets/master_detail/estimated_row_scroll.dart';
import 'package:submersion/shared/widgets/master_detail/keyboard_list_navigator.dart';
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
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/entity_table/entity_table_view.dart';
import 'package:submersion/shared/widgets/list_view_mode_toggle.dart';
import 'package:submersion/shared/widgets/master_detail/list_position_restorer.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_form_scope.dart';
import 'package:submersion/shared/widgets/master_detail/remembered_selection.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/shared/widgets/sort_bottom_sheet.dart';
import 'package:submersion/features/courses/domain/constants/course_field.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/features/courses/presentation/widgets/course_card.dart';
import 'package:submersion/features/courses/presentation/widgets/course_status_filter_chips.dart';
import 'package:submersion/shared/widgets/feature_accent.dart';
import 'package:submersion/shared/widgets/section_header_title.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/features/courses/domain/models/course_filter_state.dart';
import 'package:submersion/features/courses/presentation/providers/course_query_providers.dart';
import 'package:submersion/features/courses/presentation/providers/course_trip_cost_providers.dart';
import 'package:submersion/features/courses/query/course_query_entity.dart';
import 'package:submersion/features/query/presentation/widgets/entity_search_action.dart';
import 'package:submersion/features/query/presentation/widgets/entity_search_frame.dart';
import 'package:submersion/features/query/presentation/providers/query_id_set_providers.dart';
import 'package:submersion/features/query/presentation/widgets/query_filter_sheet.dart';
import 'package:submersion/features/courses/presentation/providers/course_list_count_provider.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_context.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/settings/presentation/providers/list_arrangement_writes.dart';

/// Content widget for the course list
class CourseListContent extends ConsumerStatefulWidget {
  /// How many actions the phone app bar shows, for Training to reserve room
  /// for the widest of its tabs' bars (#5947).
  static const int phoneActionCount = 4;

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

  const CourseListContent({
    super.key,
    this.onItemSelected,
    this.selectedId,
    this.showAppBar = true,
    this.floatingActionButton,
    this.selectionController,
    this.headerTitle,
  });

  @override
  ConsumerState<CourseListContent> createState() => _CourseListContentState();
}

class _CourseListContentState extends ConsumerState<CourseListContent> {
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

  /// Brings the list back to the course last opened when it is built again
  /// after the diver left it (#3301).
  late final ListPositionRestorer _positionRestorer = ListPositionRestorer(
    controller: _scrollController,
    attempt: _restoreRememberedCourse,
  );

  @override
  void initState() {
    super.initState();
    _positionRestorer.start(ref, filteredCoursesProvider);
  }

  /// One try at showing the selected course (one in the address) or, failing
  /// that, the course last opened, for [_positionRestorer]: true once there
  /// is nothing left to wait for. A list pushed over another page starts at
  /// its top unless its address names one.
  bool _restoreRememberedCourse() {
    if (!mounted) return true;
    return restoreListPosition(
      context,
      items: ref.read(filteredCoursesProvider),
      selectedId: widget.selectedId,
      rememberedId: ref.read(highlightedCourseIdProvider),
      idOf: (item) => item.id,
      controller: _scrollController,
      scrollTo: _jumpToCourse,
    );
  }

  /// Jumps the list to course [id], for a list being restored; a jump
  /// rather than an animation, so the list does not visibly travel from the
  /// top.
  void _jumpToCourse(String id) {
    final items = ref.read(filteredCoursesProvider).value;
    if (items == null) return;
    final index = items.indexWhere((item) => item.id == id);
    if (index < 0) return;
    scrollToEstimatedRow(
      _scrollController,
      index: index,
      rowCount: items.length,
      jump: true,
    );
  }

  @override
  void dispose() {
    _positionRestorer.dispose();
    _scrollController.dispose();
    if (_ownsSelection) _selection.dispose();
    super.dispose();
  }

  void _handleItemTap(Course course) {
    ref.read(highlightedCourseIdProvider.notifier).state = course.id;
    forgetClosedPane(ref, RecordListSection.courses);
    if (widget.onItemSelected != null) {
      widget.onItemSelected!(course.id);
    } else {
      context.push('/courses/${course.id}');
    }
  }

  void _setStatus(CourseStatusFilter status) {
    final notifier = ref.read(courseFilterProvider.notifier);
    notifier.state = notifier.state.copyWith(status: status);
  }

  void _setQuery(QueryNode? query) => setCourseQuery(ref, query);

  void _openQueryFilter() => showQueryFilterSheet(
    context,
    subject: QuerySubject.courses,
    root: courseQueryEntity,
    initial: ref.read(courseFilterProvider).query,
    onApply: setCourseQuery,
  );

  /// The list body with the query's chips above it (#2365).
  Widget _withQueryChips(Widget child) => EntitySearchFrame(
    subject: QuerySubject.courses,
    root: courseQueryEntity,
    query: ref.watch(courseFilterProvider).query,
    onChanged: _setQuery,
    child: child,
  );

  /// Marks [id] as the record last opened, as a tap on its row does, so a
  /// hold that opened it for editing leaves its row marked on return. A
  /// detail pane beside the list already marks its own record: marking the
  /// held one as well would leave two rows marked.
  void _markOpenedForEdit(String id) {
    if (widget.selectedId != null) return;
    ref.read(highlightedCourseIdProvider.notifier).state = id;
    forgetClosedPane(ref, RecordListSection.courses);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(certificationCatalogSyncProvider);
    final viewMode = ref.watch(courseListViewModeProvider);
    final coursesAsync = ref.watch(filteredCoursesProvider);

    // Table mode uses a dedicated scaffold with column configuration support.
    if (viewMode == ListViewMode.table) {
      return _buildTableModeScaffold(context, coursesAsync);
    }

    final sort = ref.watch(courseSortProvider);

    // List mode sorts; the table keeps the provider's order. selectableIds
    // follow whichever is rendering, and the prune below works on membership,
    // so both modes prune to the same filtered courses.
    final visibleCourses = _visibleCourses(
      coursesAsync.value ?? const [],
      sort,
    );
    final visibleIds = visibleCourses.map((c) => c.id).toList();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _selection.pruneToSettled(
          coursesAsync,
          (rows) => rows.map((c) => c.id),
        );
      }
    });

    // Built inside the selection listener below so rows re-render as checks
    // change; computing it here would leave the list frozen mid-selection.
    Widget buildContent() {
      return _withQueryChips(
        coursesAsync.when(
          data: (courses) {
            final sorted = _visibleCourses(courses, sort);
            return sorted.isEmpty
                ? _buildEmptyState(context)
                : _buildCourseList(context, sorted);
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
                  ? _buildSelectionBar(visibleCourses, SelectionBarShell.pane)
                  : _buildCompactAppBar(context),
              _buildFilterChips(context),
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
        builder: (context, selection, _) => LayoutBuilder(
          builder: (context, constraints) {
            final actions = _phoneActions(context);
            final header = widget.headerTitle;
            final chips = _buildFilterChips(context, inBar: true);
            final inlineChips = chips.asInline(context);
            // At compact height the chips join the switch's row (#5947). They
            // stay out of the body while selecting, when the selection bar
            // has the row, so starting a selection does not push the list
            // down under the finger.
            final chipsLeaveBody =
                header != null &&
                sectionHeaderHoldsInline(
                  context,
                  header: header,
                  actionCount: actions.length,
                  width: constraints.maxWidth,
                  inline: inlineChips,
                );
            return Scaffold(
              appBar: _pinAppBar(
                selection.isActive
                    ? _buildSelectionBar(
                        visibleCourses,
                        SelectionBarShell.appBar,
                      )
                    : _buildPhoneAppBar(
                        context,
                        actions: actions,
                        width: constraints.maxWidth,
                        inline: chipsLeaveBody ? inlineChips : null,
                      ),
              ),
              body: Column(
                children: [
                  if (!chipsLeaveBody) _buildFilterChips(context),
                  Expanded(child: buildContent()),
                ],
              ),
              floatingActionButton: selection.isActive
                  ? null
                  : widget.floatingActionButton,
            );
          },
        ),
      ),
    );
  }

  /// The phone app bar's actions, [CourseListContent.phoneActionCount] of
  /// them.
  List<Widget> _phoneActions(BuildContext context) {
    final actions = _phoneActionList(context);
    assert(actions.length == CourseListContent.phoneActionCount);
    return actions;
  }

  List<Widget> _phoneActionList(BuildContext context) => [
    IconButton(
      icon: const Icon(Icons.sort),
      tooltip: context.l10n.courses_action_sort,
      onPressed: () => _showSortSheet(context),
    ),
    EntitySearchAction(
      subject: QuerySubject.courses,
      active: ref.watch(courseFilterProvider).query != null,
    ),
    QueryFilterButton(
      active: ref.watch(courseFilterProvider).query != null,
      onPressed: _openQueryFilter,
    ),
    PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert),
      onSelected: (value) {
        if (value.startsWith('view_')) {
          final mode = ListViewMode.fromName(value.replaceFirst('view_', ''));
          ref.read(settingsProvider.notifier).setCourseListViewMode(mode);
        }
      },
      itemBuilder: (context) {
        final currentMode = ref.read(courseListViewModeProvider);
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
  ];

  /// The filtered courses, sorted. Shared by the list and by the pruning in
  /// [build] so the selection never holds a course the filter has hidden.
  List<Course> _visibleCourses(
    List<Course> courses,
    SortState<CourseSortField> sort,
  ) => applyCourseSorting(courses, sort, catalog: context.certificationCatalog);

  /// Course-specific extras. Select-all, deselect-all and delete come from
  /// SelectionAppBar.
  List<BulkAction> _bulkActions(List<Course> courses) {
    return [
      BulkAction(
        id: 'mark_complete',
        icon: Icons.check_circle_outline,
        label: context.l10n.courses_dialog_complete,
        // Completing an already-completed course is meaningless, so the
        // action requires a uniformly in-progress selection.
        isEnabled: (ids) {
          final checked = courses.where((c) => ids.contains(c.id));
          return checked.isNotEmpty && checked.every((c) => c.isInProgress);
        },
        onInvoke: _markSelectedComplete,
      ),
    ];
  }

  SelectionAppBar _buildSelectionBar(
    List<Course> courses,
    SelectionBarShell shell,
  ) {
    return SelectionAppBar(
      controller: _selection,
      selectableIds: courses.map((c) => c.id).toList(),
      actions: _bulkActions(courses),
      shell: shell,
      maxInlineActions: shell == SelectionBarShell.pane ? 1 : 3,
      onDelete: _confirmAndDelete,
    );
  }

  /// One tap policy for every course row.
  void _handleRowTap(Course course) {
    if (SelectableListScope.isModifierPressed()) {
      _selection.enterImplicit(course.id);
      return;
    }
    if (_isSelectionMode) {
      _selection.toggle(course.id);
      return;
    }
    _handleItemTap(course);
  }

  /// Mark every checked course complete, mirroring the per-course action.
  Future<BulkActionOutcome> _markSelectedComplete() async {
    final ids = _selectedIds.toList();
    if (ids.isEmpty) return BulkActionOutcome.cancelled;
    final courses = (ref.read(filteredCoursesProvider).value ?? const [])
        .where((c) => ids.contains(c.id))
        .toList();

    final notifier = ref.read(courseListNotifierProvider.notifier);
    _selection.exit();
    final now = DateTime.now();
    for (final course in courses) {
      await notifier.updateCourse(course.copyWith(completionDate: now));
    }
    return BulkActionOutcome.completed;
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
    final notifier = ref.read(courseListNotifierProvider.notifier);
    _selection.exit();
    for (final id in ids) {
      await notifier.deleteCourse(id);
    }
    if (!mounted) return BulkActionOutcome.completed;
    messenger.showSnackBar(
      SnackBar(
        content: Text(context.l10n.common_bulkDelete_snackbar(ids.length)),
      ),
    );
    return BulkActionOutcome.completed;
  }

  /// Build the full scaffold/layout for table mode.
  ///
  /// When embedded inside [TableModeLayout] (showAppBar: false), provides
  /// only the compact app bar and the table content.
  Widget _buildTableModeScaffold(
    BuildContext context,
    AsyncValue<List<Course>> coursesAsync,
  ) {
    // The table renders the same filtered courses as the list modes (status
    // chips and query), so pruning follows what is on screen.
    final visibleIds = (coursesAsync.value ?? const <Course>[])
        .map((c) => c.id)
        .toList();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _selection.pruneToSettled(
          coursesAsync,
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
          final courses = coursesAsync.value ?? const <Course>[];
          // Table mode has no app bar of its own: "Select items" sits in the
          // page header's overflow menu, and the contextual bar opens above
          // the table while selecting.
          return Column(
            children: [
              if (selection.isActive)
                _buildSelectionBar(courses, SelectionBarShell.pane),
              // The status chips filter the table too (#2365), so they show
              // here as well: a status set in list mode stays visible and
              // resettable after switching to the table.
              _buildFilterChips(context),
              Expanded(
                child: _withQueryChips(
                  _buildTableView(context, ref.watch(tableCoursesProvider)),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Build the [EntityTableView] for course table mode.
  Widget _buildTableView(
    BuildContext context,
    AsyncValue<List<Course>> coursesAsync,
  ) {
    return coursesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, s) => _buildErrorState(context, e),
      data: (courses) {
        if (courses.isEmpty) {
          return _buildEmptyState(context);
        }
        final config = ref.watch(courseTableConfigProvider);
        final notifier = ref.read(courseTableConfigProvider.notifier);
        final units = ref.watch(unitFormatterProvider);

        return EntityTableView<Course, CourseField>(
          entities: courses,
          idExtractor: (c) => c.id,
          adapter: CourseFieldAdapter.withCatalog(context.certificationCatalog),
          config: config,
          units: units,
          onSortFieldChanged: notifier.setSortField,
          onResizeColumn: notifier.resizeColumn,
          onHideColumn: notifier.hideColumn,
          onEntityTapDown: (id) {
            ref.read(highlightedCourseIdProvider.notifier).state = id;
            // The same row again sets no new highlight; the pane is reopened all
            // the same, so it is no longer one the diver emptied (#3301).
            forgetClosedPane(ref, RecordListSection.courses);
          },
          onEntityTap: (id) {
            if (_isSelectionMode) _selection.toggle(id);
          },
          onEntityDoubleTap: (id) {
            context.push('/courses/$id');
          },
          selectedIds: _selectedIds,
          isSelectionMode: _isSelectionMode,
          highlightedId: ref.watch(highlightedCourseIdProvider),
        );
      },
    );
  }

  /// [bar], or [bar] held still by the header's host while Training's tabs
  /// slide, so only the list under it moves (#3465).
  PreferredSizeWidget _pinAppBar(PreferredSizeWidget bar) =>
      widget.headerTitle?.pinAppBar(bar) ?? bar;

  /// The phone app bar: the plain title with its actions beside it, or a
  /// [SectionHeaderTitle] laid out by [sectionHeaderPhoneAppBar], which
  /// takes [inline] at compact height.
  AppBar _buildPhoneAppBar(
    BuildContext context, {
    required List<Widget> actions,
    required double width,
    SectionHeaderInline? inline,
  }) {
    final subtitle = courseListCountLabel(context, ref);
    final header = widget.headerTitle;
    if (header == null) {
      return AppBar(
        title: FeatureAppBarTitle(
          featureId: 'courses',
          title: context.l10n.courses_title,
          subtitle: subtitle,
        ),
        actions: actions,
      );
    }
    return sectionHeaderPhoneAppBar(
      context,
      header: header,
      subtitle: subtitle,
      actions: actions,
      width: width,
      inline: inline,
    );
  }

  Widget _buildCompactAppBar(BuildContext context) {
    final viewMode = ref.watch(courseListViewModeProvider);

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
          if (viewMode != ListViewMode.table)
            IconButton(
              icon: const Icon(Icons.sort, size: 20),
              tooltip: context.l10n.courses_action_sort,
              onPressed: () => _showSortSheet(context),
            ),
          EntitySearchAction(
            subject: QuerySubject.courses,
            active: ref.watch(courseFilterProvider).query != null,
            compact: true,
          ),
          QueryFilterButton(
            active: ref.watch(courseFilterProvider).query != null,
            onPressed: _openQueryFilter,
            compact: true,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, size: 20),
            onSelected: (value) {
              if (value.startsWith('view_')) {
                final mode = ListViewMode.fromName(
                  value.replaceFirst('view_', ''),
                );
                ref.read(settingsProvider.notifier).setCourseListViewMode(mode);
              }
            },
            itemBuilder: (context) {
              final currentMode = ref.read(courseListViewModeProvider);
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
    final subtitle = courseListCountLabel(context, ref);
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
        Expanded(
          child: FeatureAppBarTitle(
            featureId: 'courses',
            title: context.l10n.courses_title,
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

  /// The status chips (#2365): a row of their own over the list, or with
  /// [inBar] the strip the phone app bar holds at compact height (#5947).
  CourseStatusFilterChips _buildFilterChips(
    BuildContext context, {
    bool inBar = false,
  }) => CourseStatusFilterChips(
    status: ref.watch(courseFilterProvider).status,
    onSelected: _setStatus,
    inBar: inBar,
  );

  Widget _buildCourseList(BuildContext context, List<Course> courses) {
    return RefreshIndicator(
      onRefresh: AppHaptics.of(context).refreshing(() async {
        ref.read(courseListNotifierProvider.notifier).refresh();
      }),
      child: KeyboardListNavigator(
        keys: [for (final c in courses) c.id],
        currentKey: widget.selectedId ?? ref.watch(highlightedCourseIdProvider),
        onMove: (id) => moveListCursor(
          context,
          canOpen: !_isSelectionMode && widget.onItemSelected != null,
          open: () => _handleRowTap(courses.firstWhere((c) => c.id == id)),
          highlight: () =>
              ref.read(highlightedCourseIdProvider.notifier).state = id,
        ),
        onActivate: (id) =>
            _handleRowTap(courses.firstWhere((c) => c.id == id)),
        child: ListView.builder(
          controller: _scrollController,
          // Lets rows that all fit still be pulled to refresh.
          physics: const AlwaysScrollableScrollPhysics(),
          // CourseCard carries its own side margin, as the other sections'
          // tiles do; the bottom padding keeps the last card clear of the FAB.
          padding: const EdgeInsets.only(bottom: 80),
          itemCount: courses.length,
          itemBuilder: (context, index) {
            final course = courses[index];
            return KeyboardListItem(
              navigationKey: course.id,
              child: HoldToEdit(
                onEdit: _isSelectionMode || course.id == widget.selectedId
                    ? null
                    : () => openForEdit(
                        context,
                        ref,
                        '/courses/${course.id}',
                        onLeave: () => _markOpenedForEdit(course.id),
                      ),
                child: CourseCard(
                  course: course,
                  isSelected:
                      widget.selectedId == course.id ||
                      ref.watch(highlightedCourseIdProvider) == course.id,
                  onTap: () => _handleRowTap(course),
                  isSelectionMode: _isSelectionMode,
                  isChecked: _selectedIds.contains(course.id),
                  onCheckChanged: (_) => _selection.toggle(course.id),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final filter = ref.watch(courseFilterProvider);
    // A query that hid every course is not "no courses yet".
    if (filter.query != null) {
      return QueryNoMatchState(onClear: () => _setQuery(null));
    }
    final message = switch (filter.status) {
      CourseStatusFilter.inProgress => context.l10n.courses_empty_noInProgress,
      CourseStatusFilter.completed => context.l10n.courses_empty_noCompleted,
      CourseStatusFilter.all => context.l10n.courses_empty_title,
    };

    // Scrolls where it is taller than the room under the header, as on a
    // phone in landscape (#5947), and stays centred where it fits.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(child: _emptyStateColumn(context, filter, message)),
        ),
      ),
    );
  }

  Widget _emptyStateColumn(
    BuildContext context,
    CourseFilterState filter,
    String message,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.school_outlined,
          size: 64,
          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
        ),
        const SizedBox(height: 16),
        Text(
          message,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          context.l10n.courses_empty_subtitle,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
          ),
        ),
        // Hidden beside an open form: it reads as the form's submit button
        // but only reopens the create form (issue #3192).
        if (filter.status == CourseStatusFilter.all &&
            !MasterDetailFormScope.hidesCreateOf(context)) ...[
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () {
              if (ResponsiveBreakpoints.isMasterDetail(context)) {
                final routerState = GoRouterState.of(context);
                context.go('${routerState.uri.path}?mode=new');
              } else {
                openNewCourse(context);
              }
            },
            icon: const Icon(Icons.add),
            label: Text(context.l10n.courses_empty_button),
          ),
        ],
      ],
    );
  }

  Widget _buildErrorState(BuildContext context, Object error) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, size: 48, color: colorScheme.error),
          const SizedBox(height: 16),
          Text(
            context.l10n.courses_error_generic(error.toString()),
            style: TextStyle(color: colorScheme.error),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              // An id-set error shows here too: run the query again as well.
              ref.invalidate(entityQueryIdsProvider);
              ref.read(courseListNotifierProvider.notifier).refresh();
            },
            child: Text(context.l10n.courses_action_retry),
          ),
        ],
      ),
    );
  }

  void _showSortSheet(BuildContext context) {
    final sort = ref.read(courseSortProvider);
    showSortBottomSheet<CourseSortField>(
      context: context,
      title: context.l10n.courses_action_sortTitle,
      currentField: sort.field,
      currentDirection: sort.direction,
      fields: CourseSortField.values,
      getFieldDisplayName: (field) => field.localizedName(context.l10n),
      getFieldIcon: (field) => field.icon,
      onSortChanged: (field, direction) {
        ref
            .read(settingsProvider.notifier)
            .setCourseSort(SortState(field: field, direction: direction));
      },
    );
  }
}
