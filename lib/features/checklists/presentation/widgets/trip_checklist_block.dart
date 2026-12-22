import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/checklists/domain/entities/trip_checklist.dart'
    as domain;
import 'package:submersion/features/checklists/domain/entities/trip_checklist_item.dart';
import 'package:submersion/features/checklists/domain/entities/trip_checklist_section.dart'
    as domain;
import 'package:submersion/features/checklists/presentation/editing/trip_checklist_writes.dart';
import 'package:submersion/features/checklists/presentation/providers/checklist_providers.dart';
import 'package:submersion/features/checklists/presentation/widgets/apply_template_sheet.dart';
import 'package:submersion/features/checklists/presentation/widgets/checklist_item_edit_sheet.dart';
import 'package:submersion/features/checklists/presentation/widgets/checklist_item_tile.dart';
import 'package:submersion/features/checklists/presentation/widgets/checklist_name_dialog.dart';
import 'package:submersion/features/checklists/presentation/widgets/checklist_snack_bar.dart';
import 'package:submersion/features/checklists/presentation/widgets/save_as_template_dialog.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/editing/trip_checklists_sitting.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/section_list_editor.dart';

/// One collapsible block for one of a trip's checklists (issue #3356): a
/// header with the checklist's name, its own progress line (shown whether
/// expanded or not), reorder arrows, and an overflow menu (apply/save
/// template, rename, clear, delete), expanding to the familiar
/// sections/items editor scoped to just this checklist.
///
/// Every checklist starts collapsed when a trip is opened: with several
/// checklists on a trip, nothing is auto-expanded, unlike this widget's
/// single-checklist predecessor. The one exception is [initiallyExpanded]:
/// [TripChecklistsPanel] sets it for the checklist it just created in this
/// session, so the diver sees its contents (or the empty-state "Add
/// section" prompt) right away instead of having to tap it open.
class TripChecklistBlock extends ConsumerWidget {
  final Trip trip;
  final domain.TripChecklist checklist;
  final bool initiallyExpanded;

  /// Null when this is the only (or first/last) checklist in its direction,
  /// disabling that arrow.
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  /// The checklists a trip page's sitting holds: this one's items and
  /// sections are drawn from it rather than from what is stored.
  final TripChecklistsHeld? held;

  /// Where this block's changes go: the trip page's sitting. Null shows the
  /// checklist without changing it: no reorder, ticks, item edits, Add item
  /// or section editing, and a menu that only saves it as a template, which
  /// makes a record of its own (the page is locked, issue #4527).
  final TripChecklistWrites? writes;
  final Map<String, bool> packedStates;
  final void Function(String, bool)? onTogglePacked;
  final ValueChanged<bool>? onAddGear;

  /// A tick while [writes] is null: the trip page unlocks and holds it
  /// (issue #5666). Null, a locked checklist's boxes do nothing.
  final void Function(TripChecklistItem item, bool isDone)? onLockedToggle;

  const TripChecklistBlock({
    super.key,
    required this.trip,
    required this.checklist,
    this.initiallyExpanded = false,
    this.onMoveUp,
    this.onMoveDown,
    this.held,
    this.writes,
    this.packedStates = const {},
    this.onTogglePacked,
    this.onAddGear,
    this.onLockedToggle,
  });

  bool get readOnly => writes == null;

  bool _isDone(TripChecklistItem item) =>
      packedStates[item.equipmentId] ?? item.isDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final held = this.held;
    final itemsAsync = held != null
        ? AsyncValue.data(held.itemsOf(checklist.id))
        : ref.watch(tripChecklistProvider(checklist.id));
    final sectionsAsync = held != null
        ? AsyncValue.data(held.sectionsOf(checklist.id))
        : ref.watch(tripChecklistSectionsProvider(checklist.id));

    // Render from AsyncValue.value so reloads do not flash a spinner
    // (established pattern - see project memory on AsyncValue flicker).
    final items = itemsAsync.value;
    final sections = sectionsAsync.value;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        // Leading, because a custom trailing replaces the expand icon, and
        // the reorder arrows there look just like one.
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(
          checklist.name,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
        ),
        subtitle: items == null
            ? null
            : Text(
                context.l10n.checklists_progress(
                  items.where(_isDone).length,
                  items.length,
                ),
              ),
        trailing: readOnly
            ? ((items ?? const []).isEmpty
                  ? null
                  : _buildSaveAsTemplateMenu(context, ref, items!, sections))
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.keyboard_arrow_up),
                    onPressed: onMoveUp,
                    tooltip: WidgetsLocalizations.of(context).reorderItemUp,
                  ),
                  IconButton(
                    icon: const Icon(Icons.keyboard_arrow_down),
                    onPressed: onMoveDown,
                    tooltip: WidgetsLocalizations.of(context).reorderItemDown,
                  ),
                  _buildOverflowMenu(
                    context,
                    ref,
                    items ?? const [],
                    sections ?? const [],
                  ),
                ],
              ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: _buildBody(
              context,
              itemsAsync,
              sectionsAsync,
              ref,
              items,
              sections,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AsyncValue<List<TripChecklistItem>> itemsAsync,
    AsyncValue<List<domain.TripChecklistSection>> sectionsAsync,
    WidgetRef ref,
    List<TripChecklistItem>? items,
    List<domain.TripChecklistSection>? sections,
  ) {
    if (items == null || sections == null) {
      if (itemsAsync.hasError || sectionsAsync.hasError) {
        final error = itemsAsync.hasError
            ? itemsAsync.error
            : sectionsAsync.error;
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Text(error.toString()),
        );
      }
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(),
        ),
      );
    }

    // Folded case-insensitively so two differently-cased section titles
    // don't both show up in the add/edit sheet's suggestions.
    final seenSectionTitles = <String>{};
    final sectionTitles = [
      for (final s in sections)
        if (seenSectionTitles.add(s.title.toLowerCase())) s.title,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // A diver may lay out empty sections before adding any items (the
        // whole point of issue #3360's "create a section empty" case), so
        // the planning invitation is shown alongside the section editor,
        // not instead of it. Otherwise a brand new checklist with
        // neither items nor sections would have no way to create that
        // first section at all, since the only "+ Add section" affordance
        // lives inside the editor this would otherwise hide.
        if (items.isEmpty && sections.isEmpty) _buildEmptyState(context),
        _buildGroupedItems(context, ref, items, sections, sectionTitles),
        if (!readOnly)
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.add),
                label: Text(context.l10n.checklists_addItem),
                onPressed: () => showChecklistItemEditSheet(
                  context: context,
                  checklistId: checklist.id,
                  categorySuggestions: sectionTitles,
                  writes: writes!,
                ),
              ),
              if (onAddGear case final add?) ...[
                TextButton.icon(
                  icon: const Icon(Icons.inventory_2_outlined),
                  label: Text(context.l10n.checklists_addGear),
                  onPressed: () => add(false),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.layers_outlined),
                  label: Text(context.l10n.checklists_addGearSet),
                  onPressed: () => add(true),
                ),
              ],
            ],
          ),
      ],
    );
  }

  /// Saving as a template makes a template of what the page shows, held
  /// rows included, at once: it is another record. Due dates become offsets
  /// from the trip's start as the changes see it (a sitting's working one).
  void _saveAsTemplate(
    BuildContext context,
    WidgetRef ref,
    List<TripChecklistItem> items,
    List<domain.TripChecklistSection>? sections,
  ) => showSaveAsTemplateDialog(
    context: context,
    trip: writes?.trip ?? trip,
    checklistId: checklist.id,
    initialName: checklist.name,
    rows: held == null ? null : (sections: sections ?? const [], items: items),
  );

  /// A locked page's menu: only what makes another record.
  Widget _buildSaveAsTemplateMenu(
    BuildContext context,
    WidgetRef ref,
    List<TripChecklistItem> items,
    List<domain.TripChecklistSection>? sections,
  ) => PopupMenuButton<String>(
    onSelected: (_) => _saveAsTemplate(context, ref, items, sections),
    itemBuilder: (context) => [
      PopupMenuItem(
        value: 'save',
        child: Text(context.l10n.checklists_menu_saveAsTemplate),
      ),
    ],
  );

  Widget _buildOverflowMenu(
    BuildContext context,
    WidgetRef ref,
    List<TripChecklistItem> items,
    List<domain.TripChecklistSection> sections,
  ) {
    return PopupMenuButton<String>(
      onSelected: (value) {
        switch (value) {
          case 'apply':
            _applyTemplate(context, ref);
          case 'save':
            _saveAsTemplate(context, ref, items, sections);
          case 'clear':
            _clearChecklist(context, ref, items.length);
          case 'rename':
            _renameChecklist(context, ref);
          case 'delete':
            _deleteChecklist(context, ref);
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'apply',
          child: Text(context.l10n.checklists_menu_applyTemplate),
        ),
        PopupMenuItem(
          value: 'save',
          enabled: items.isNotEmpty,
          child: Text(context.l10n.checklists_menu_saveAsTemplate),
        ),
        PopupMenuItem(
          value: 'clear',
          enabled: items.isNotEmpty,
          child: Text(context.l10n.checklists_menu_clearAll),
        ),
        PopupMenuItem(
          value: 'rename',
          child: Text(context.l10n.checklists_menu_rename),
        ),
        PopupMenuItem(
          value: 'delete',
          child: Text(context.l10n.checklists_menu_delete),
        ),
      ],
    );
  }

  /// Replaces this checklist's entire content with a chosen template, after
  /// a destructive-replace confirmation (issue #3356): unlike the trip-wide
  /// merge the pre-#3356 single checklist used, picking a template here
  /// never mixes with what the checklist already has. It wholesale swaps it,
  /// the same way picking a different template for an already-applied
  /// checklist is expected to work. An empty checklist has nothing to lose,
  /// so it skips the confirmation.
  Future<void> _applyTemplate(BuildContext context, WidgetRef ref) async {
    final templateId = await showTemplatePickerSheet(context: context);
    if (templateId == null || !context.mounted) return;

    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);

    final template = await ref.read(
      checklistTemplateProvider(templateId).future,
    );
    if (!context.mounted) return;
    if (template == null) {
      showChecklistSnackBar(messenger, l10n.checklists_apply_templateGone);
      return;
    }

    // Read now, not when the menu opened: a sync can fill the checklist while
    // the picker is up, and this decides whether the diver gets warned.
    final repository = writes!;
    final isEmpty = await repository.isChecklistEmpty(checklist.id);
    if (!context.mounted) return;

    if (!isEmpty) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.checklists_replaceTemplate_title),
          content: Text(
            l10n.checklists_replaceTemplate_content(
              checklist.name,
              template.name,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.checklists_replaceTemplate_confirm),
            ),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
    }

    try {
      final result = await repository.replaceWithTemplate(
        templateId: templateId,
        checklistId: checklist.id,
      );
      if (!context.mounted) return;
      showChecklistSnackBar(
        messenger,
        l10n.checklists_apply_success(result.added),
      );
    } on StateError {
      if (!context.mounted) return;
      showChecklistSnackBar(messenger, l10n.checklists_apply_templateGone);
    }
  }

  /// Drops this checklist's items but keeps its sections, after confirming.
  /// The count is taken from the items already on screen so the dialog
  /// cannot promise a number the user never saw; the repository re-reads
  /// the rows it deletes and logs a tombstone per item, so a concurrent
  /// edit cannot slip through unsynced.
  Future<void> _clearChecklist(
    BuildContext context,
    WidgetRef ref,
    int count,
  ) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final repository = writes!;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.checklists_clear_title),
        content: Text(l10n.checklists_clear_content(count)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.checklists_clear_confirm),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await repository.clearItems(checklist.id);
    // The wipe stands either way, being the user's confirmed intent, but its
    // confirmation belongs to a page that may be gone: the route can be
    // popped while the dialog is open or while the delete is in flight.
    if (!context.mounted) return;
    showChecklistSnackBar(messenger, l10n.checklists_clear_success(count));
  }

  Future<void> _renameChecklist(BuildContext context, WidgetRef ref) async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => ChecklistNameDialog(
        title: context.l10n.checklists_renameChecklist_title,
        initialName: checklist.name,
      ),
    );
    if (name == null || !context.mounted) return;
    await writes!.renameChecklist(checklist.id, name);
  }

  Future<void> _deleteChecklist(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.checklists_delete_title),
        content: Text(l10n.checklists_delete_content(checklist.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.checklists_delete_confirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await writes!.deleteChecklist(checklist.id);
  }

  Widget _buildEmptyState(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        // A trip not dated yet is still being planned (issue #5287).
        !trip.hasDates || trip.isUpcoming
            ? context.l10n.checklists_empty_upcoming
            : context.l10n.checklists_empty_past,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildGroupedItems(
    BuildContext context,
    WidgetRef ref,
    List<TripChecklistItem> items,
    List<domain.TripChecklistSection> sections,
    List<String> sectionTitles,
  ) {
    // Null while locked: the callbacks below that use it are offered only
    // with writes.
    final repository = writes;
    final itemsBySection = <String, List<TripChecklistItem>>{
      for (final s in sections) s.id: [],
    };
    final unsectioned = <TripChecklistItem>[];
    for (final item in items) {
      final bucket = item.sectionId == null
          ? null
          : itemsBySection[item.sectionId];
      if (bucket == null) {
        unsectioned.add(item);
      } else {
        bucket.add(item);
      }
    }

    final sectionById = {for (final s in sections) s.id: s};

    Widget buildItem(BuildContext context, TripChecklistItem item) {
      // sectionId is a cross-table reference with no guaranteed arrival
      // order under sync (a section's delete can apply before this item's
      // own update does), so a dangling id must degrade to "no section"
      // rather than throw.
      final sectionTitle = item.sectionId == null
          ? null
          : sectionById[item.sectionId]?.title;
      final gearId = item.equipmentId;
      final togglePacked = onTogglePacked;
      final isDone = _isDone(item);
      return ChecklistItemTile(
        item: isDone == item.isDone ? item : item.copyWith(isDone: isDone),
        showOverdue: !trip.hasDates || trip.isUpcoming,
        onToggle: readOnly
            ? switch (onLockedToggle) {
                final toggle? => (value) => toggle(item, value),
                null => null,
              }
            : switch (gearId) {
                null => (value) => repository!.toggleDone(
                  item.id,
                  isDone: value,
                ),
                final id
                    when packedStates.containsKey(id) && togglePacked != null =>
                  (value) => togglePacked(id, value),
                _ => null,
              },
        onEdit: readOnly
            ? null
            : () => showChecklistItemEditSheet(
                context: context,
                checklistId: checklist.id,
                item: item,
                categorySuggestions: sectionTitles,
                currentSectionTitle: sectionTitle,
                writes: writes!,
              ),
      );
    }

    return SectionListEditor<TripChecklistItem>(
      sections: [
        for (final s in sections)
          SectionGroup(id: s.id, title: s.title, items: itemsBySection[s.id]!),
      ],
      unsectionedItems: unsectioned,
      itemId: (item) => item.id,
      itemBuilder: buildItem,
      readOnly: readOnly,
      addSectionLabel: context.l10n.sectionEditor_addSection,
      newSectionTitle: context.l10n.sectionEditor_newSectionTitle,
      noSectionLabel: context.l10n.sectionEditor_noSection,
      onAddSection: (title) async {
        await repository!.createSection(
          checklistId: checklist.id,
          title: title,
        );
      },
      onRenameSection: (id, title) => repository!.renameSection(id, title),
      onReorderSections: (orderedIds) =>
          repository!.reorderSections(checklist.id, orderedIds),
      onDeleteSection: (id, {moveItemsToSectionId}) => repository!
          .deleteSection(id, moveItemsToSectionId: moveItemsToSectionId),
      onMoveItem: (itemId, targetSectionId, orderedIds) => repository!.moveItem(
        checklistId: checklist.id,
        itemId: itemId,
        targetSectionId: targetSectionId,
        orderedIds: orderedIds,
      ),
      onDeleteItem: (item) => repository!.deleteItem(item.id),
    );
  }
}
