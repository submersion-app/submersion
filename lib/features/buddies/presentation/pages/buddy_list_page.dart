import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/query/presentation/widgets/entity_search_action.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/features/buddies/domain/constants/buddy_field.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/table_selection_owner.dart';
import 'package:submersion/shared/widgets/entity_table/entity_table_column_picker.dart';
import 'package:submersion/shared/widgets/list_view_mode_toggle.dart';
import 'package:submersion/shared/widgets/logbook_menu.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_scaffold.dart';
import 'package:submersion/shared/widgets/master_detail/remembered_selection.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/shared/widgets/table_mode_layout/table_mode_layout.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_list_content.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_summary_widget.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_groups_menu_item.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_sort_sheet.dart';
import 'package:submersion/features/buddies/presentation/pages/buddy_detail_page.dart';
import 'package:submersion/features/buddies/presentation/pages/buddy_edit_routes.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_query_providers.dart';
import 'package:submersion/features/buddies/query/buddy_query_entity.dart';
import 'package:submersion/features/query/presentation/widgets/query_filter_sheet.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_list_count_provider.dart';
import 'package:submersion/features/buddies/presentation/widgets/swap/swap_with_buddy_button.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_context.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';

class BuddyListPage extends ConsumerStatefulWidget {
  const BuddyListPage({super.key});

  @override
  ConsumerState<BuddyListPage> createState() => _BuddyListPageState();
}

class _BuddyListPageState extends ConsumerState<BuddyListPage>
    with TableSelectionOwner {
  @override
  Widget build(BuildContext context) {
    ref.watch(certificationCatalogSyncProvider);
    final fab = !offersLogbookChanges
        ? null
        : FloatingActionButton.extended(
            onPressed: () {
              final isDesktop = ResponsiveBreakpoints.isMasterDetail(context);
              final viewMode = ref.read(buddyListViewModeProvider);
              if (isDesktop && viewMode != ListViewMode.table) {
                final state = GoRouterState.of(context);
                final currentPath = state.uri.path;
                context.go('$currentPath?mode=new');
              } else {
                openNewBuddy(context);
              }
            },
            tooltip: context.l10n.buddies_action_addTooltip,
            icon: const Icon(Icons.person_add),
            label: Text(context.l10n.buddies_action_add),
          );

    resetTableSelectionOffTable(buddyListViewModeProvider);

    // Table mode: use shared TableModeLayout for full-width table with
    // optional detail pane.
    final viewMode = ref.watch(buddyListViewModeProvider);
    if (viewMode == ListViewMode.table) {
      return FocusTraversalGroup(
        child: TableModeLayout(
          sectionKey: 'buddies',
          rememberedSelectedId: ref.watch(rememberedBuddyIdProvider),
          appBarTitle: context.l10n.nav_buddies,
          appBarSubtitle: buddyListCountLabel(context, ref),
          tableContent: BuddyListContent(
            showAppBar: false,
            selectionController: tableSelection,
          ),
          detailBuilder: (context, buddyId) => BuddyDetailPage(
            buddyId: buddyId,
            embedded: true,
            onDeleted: () {
              final state = GoRouterState.of(context);
              context.go(state.uri.path);
            },
          ),
          summaryBuilder: (context) => const BuddySummaryWidget(),
          // The page opened unlocked (issue #4527).
          editBuilder: (context, buddyId, onSaved, onCancel) => buddyEditPane(
            context,
            buddyId,
            onSaved,
            onCancel,
            onDeleted: () => context.go(GoRouterState.of(context).uri.path),
          ),
          // The page on a new buddy (plan 11).
          createBuilder: (context, onSaved, onCancel) =>
              newBuddyPane(context, onSaved, onCancel),
          selectedId: ref.watch(highlightedBuddyIdProvider),
          onEntitySelected: (id) {
            ref.read(highlightedBuddyIdProvider.notifier).state = id;
          },
          columnSettingsAction: IconButton(
            icon: const Icon(Icons.view_column_outlined),
            tooltip: context.l10n.columnConfig_tooltip_columnSettings,
            onPressed: () => showEntityTableColumnPicker<BuddyField>(
              context,
              configProvider: buddyTableConfigProvider,
              adapter: BuddyFieldAdapter.withCatalog(
                context.certificationCatalog,
              ),
            ),
          ),
          appBarActions: [
            const SwapWithBuddyButton(iconSize: 20),
            EntitySearchAction(
              subject: QuerySubject.buddies,
              active: ref.watch(buddyQueryProvider) != null,
              tooltip: context.l10n.buddies_action_search,
              compact: true,
            ),
            QueryFilterAction(
              provider: buddyQueryProvider,
              subject: QuerySubject.buddies,
              root: buddyQueryEntity,
              compact: true,
            ),
            IconButton(
              icon: const Icon(Icons.sort, size: 20),
              tooltip: context.l10n.buddies_action_sort,
              onPressed: () {
                showBuddySortSheet(context, ref, includeGroupBySelector: false);
              },
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, size: 20),
              onSelected: (value) {
                if (value == manageBuddyGroupsMenuValue) {
                  openBuddyGroups(context);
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
                    manageBuddyGroupsMenuItem(context),
                  ],
                  changing: const {manageBuddyGroupsMenuValue},
                );
              },
            ),
          ],
          floatingActionButton: fab,
        ),
      );
    }

    // Desktop: Use master-detail layout
    if (ResponsiveBreakpoints.isMasterDetail(context)) {
      return FocusTraversalGroup(
        child: MasterDetailScaffold(
          sectionId: RecordListSection.buddies,
          rememberedSelectedId: ref.watch(rememberedBuddyIdProvider),
          masterBuilder: (context, onItemSelected, selectedId) =>
              BuddyListContent(
                onItemSelected: onItemSelected,
                selectedId: selectedId,
                showAppBar: false,
              ),
          detailBuilder: (context, buddyId) => BuddyDetailPage(
            buddyId: buddyId,
            embedded: true,
            onDeleted: () {
              final state = GoRouterState.of(context);
              context.go(state.uri.path);
            },
          ),
          summaryBuilder: (context) => const BuddySummaryWidget(),
          // The page opened unlocked (issue #4527).
          editBuilder: (context, buddyId, onSaved, onCancel) => buddyEditPane(
            context,
            buddyId,
            onSaved,
            onCancel,
            onDeleted: () => context.go(GoRouterState.of(context).uri.path),
          ),
          // The page on a new buddy (plan 11).
          createBuilder: (context, onSaved, onCancel) =>
              newBuddyPane(context, onSaved, onCancel),
          floatingActionButton: fab,
        ),
      );
    }

    // Mobile: Use list content with full scaffold
    return FocusTraversalGroup(
      child: BuddyListContent(showAppBar: true, floatingActionButton: fab),
    );
  }
}
