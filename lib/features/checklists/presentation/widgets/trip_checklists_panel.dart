import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/checklists/domain/entities/trip_checklist.dart'
    as domain;
import 'package:submersion/features/checklists/domain/entities/trip_checklist_item.dart';
import 'package:submersion/features/checklists/presentation/editing/trip_checklist_writes.dart';
import 'package:submersion/features/checklists/presentation/providers/checklist_providers.dart';
import 'package:submersion/features/checklists/presentation/widgets/apply_template_sheet.dart';
import 'package:submersion/features/checklists/presentation/widgets/checklist_name_dialog.dart';
import 'package:submersion/features/checklists/presentation/widgets/checklist_snack_bar.dart';
import 'package:submersion/features/checklists/presentation/widgets/trip_checklist_block.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/equipment_picker_sheet.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/equipment_set_picker_sheet.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_packed_item.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_ids.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_slots.dart';
import 'package:submersion/features/trips/presentation/editing/trip_checklists_sitting.dart';
import 'package:submersion/features/trips/presentation/editing/trip_gear_sitting.dart';
import 'package:submersion/features/trips/presentation/providers/trip_cylinder_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_equipment_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_list.dart';

const _log = LoggerService('tripChecklistsPanel');

/// A trip's checklists (issue #3356): a list of collapsible
/// [TripChecklistBlock]s, one per checklist, with a persistent "add
/// checklist" row always at the bottom. Replaces the old single flat
/// `TripChecklistSection` now that a trip can carry several independently
/// named, independently tracked lists.
///
/// The always-present "add checklist" placeholder shares the same overflow
/// menu every checklist block has, plus one entry of its own: "New
/// checklist...", which prompts for a name and creates an empty checklist
/// (the diver can add sections/items by hand, or save it as a template
/// later through that checklist's own menu). "Apply template..." instead
/// creates a new checklist named after the picked template and applies its
/// items, with no name prompt. Tapping anywhere on the row opens that same
/// menu: the whole row is one bigger target for the one thing it does.
///
/// Whichever way a checklist was just created, it renders expanded (see
/// [TripChecklistBlock.initiallyExpanded]) so the diver sees its contents,
/// or the empty-state "Add section" prompt, right away; every other
/// checklist still starts collapsed.
class TripChecklistsPanel extends ConsumerStatefulWidget {
  final Trip trip;

  /// The trip page's open sitting: the checklists it holds are shown, and
  /// every change waits for its Save. Null shows the checklists without
  /// changing them: the page is locked (issue #4527). On a trip page a
  /// tick there still works: it unlocks the page first (issue #5666).
  final EditSession<Trip>? editing;

  const TripChecklistsPanel({super.key, required this.trip, this.editing});

  @override
  ConsumerState<TripChecklistsPanel> createState() =>
      _TripChecklistsPanelState();
}

class _TripChecklistsPanelState extends ConsumerState<TripChecklistsPanel>
    with AutomaticKeepAliveClientMixin {
  final _addMenuKey = GlobalKey<PopupMenuButtonState<String>>();
  Set<String> _justCreatedChecklistIds = const {};

  /// Checklists a tick on the locked page unlocked it from: unlocking
  /// rebuilds every block, and these open again so the diver keeps the
  /// list they were ticking (issue #5666).
  Set<String> _tickedOpenChecklistIds = const {};

  // TabBarView disposes a tab it moves away from, which would collapse every
  // block on the way back. Not a PageStorageKey on the tiles: a TextField
  // inside one would read the tile's stored bool as its scroll offset.
  @override
  bool get wantKeepAlive => true;

  @override
  void didUpdateWidget(covariant TripChecklistsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The sitting a tick opened has ended: relocking redraws the blocks
    // collapsed, as it always has, not reopened as they were ticked.
    if (oldWidget.editing != null && widget.editing == null) {
      _tickedOpenChecklistIds = const {};
    }
  }

  /// Where this panel's changes go: the sitting's, or none while locked.
  TripChecklistWrites? _writes;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final editing = widget.editing;
    if (editing != null) {
      final list = _checklistsList();
      final writes = _checklistWrites(editing, list);
      _writes = writes;
      final packed = _packedGearList();
      final gearWrites = _gearWrites(editing, packed);
      return ListenableBuilder(
        listenable: Listenable.merge([
          list.changes(editing),
          packed.changes(editing),
        ]),
        builder: (context, _) {
          final held = heldChecklistsOf(editing, list);
          if (held == null) {
            return list.failed(editing)
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(context.l10n.common_error_tryAgain),
                  )
                : const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator(),
                    ),
                  );
          }
          final gear = packed.current(editing);
          final packedIds = gear?.map((entry) => entry.item.id).toSet();
          return Consumer(
            builder: (context, ref, _) {
              final inventory =
                  held.items.any((item) => item.equipmentId != null)
                  ? ref.watch(allEquipmentProvider).value
                  : null;
              final available = {
                for (final item in inventory ?? const <EquipmentItem>[])
                  if (!item.isOutsideKit) item.id: item,
              };
              return _buildList(
                context,
                held.checklists,
                held: held,
                packedStates: packedIds == null
                    ? const {}
                    : {
                        for (final item in held.items)
                          if (item.equipmentId case final id?
                              when available.containsKey(id))
                            id: packedIds.contains(id),
                      },
                onTogglePacked: gear == null || inventory == null
                    ? null
                    : (id, isPacked) async {
                        if (!isPacked) {
                          await gearWrites.unpack(id);
                          return;
                        }
                        final item = available[id];
                        if (item == null) {
                          _showTryAgain(editing);
                          return;
                        }
                        await gearWrites.pack([item]);
                      },
                onAddGear: (checklistId, fromSet) => _addGear(
                  editing,
                  writes,
                  checklistId,
                  held
                      .itemsOf(checklistId)
                      .map((i) => i.equipmentId)
                      .nonNulls
                      .toSet(),
                  fromSet: fromSet,
                ),
              );
            },
          );
        },
      );
    }
    _writes = null;
    final checklistsAsync = ref.watch(tripChecklistsProvider(widget.trip.id));
    final checklists = checklistsAsync.value;

    if (checklists == null) {
      if (checklistsAsync.hasError) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Text(checklistsAsync.error.toString()),
        );
      }
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(),
        ),
      );
    }

    // A tick unlocks the page first, as a locked tab's Scan does. Without
    // a trip page around the panel there is nothing to unlock.
    final slots = TripCardSlotsScope.maybeOf(context);
    return _buildList(
      context,
      checklists,
      onLockedToggle: slots == null
          ? null
          : (item, isDone) => _tickWhileLocked(slots, item, isDone),
    );
  }

  SittingList<Trip, TripChecklistsHeld> _checklistsList() => tripChecklistsList(
    checklists: ref.read(tripChecklistsRepositoryProvider),
    items: ref.read(tripChecklistRepositoryProvider),
    viewer: () => ref.read(validatedCurrentDiverIdProvider.future),
  );

  HeldTripChecklistWrites _checklistWrites(
    EditSession<Trip> editing,
    SittingList<Trip, TripChecklistsHeld> list,
  ) => HeldTripChecklistWrites(
    session: editing,
    list: list,
    templates: ref.read(checklistTemplateRepositoryProvider),
  );

  SittingList<Trip, TripPackedItem> _packedGearList() => tripPackedGearList(
    read: (id) => ref.read(tripGearProvider(id).future),
    packs: ref.read(tripEquipmentRepositoryProvider),
  );

  HeldTripGearWrites _gearWrites(
    EditSession<Trip> editing,
    SittingList<Trip, TripPackedItem> packed,
  ) => HeldTripGearWrites(
    session: editing,
    packed: packed,
    board: tripCylindersList(
      cylinders: ref.read(tripCylinderRepositoryProvider),
      copier: ref.read(tripFillPassportCopierProvider),
    ),
  );

  /// A tick on the locked page (issue #5666): unlocks the page, then holds
  /// the tick in the new sitting once it has read what it holds, as the
  /// same tick on the unlocked page would. Gear is packed or unpacked, as
  /// its tick does there; gear that tick could not reach (gone, or on the
  /// wish list) only unlocks.
  Future<void> _tickWhileLocked(
    TripCardSlots slots,
    TripChecklistItem item,
    bool isDone,
  ) async {
    final session = slots.unlockAt(TripCardId.checklists);
    if (session == null) return;
    setState(() {
      _tickedOpenChecklistIds = {..._tickedOpenChecklistIds, item.checklistId};
    });
    final gearId = item.equipmentId;
    try {
      if (gearId == null) {
        final list = _checklistsList();
        final writes = _checklistWrites(session, list);
        if (await list.currentOrRead(session) == null) return;
        await writes.toggleDone(item.id, isDone: isDone);
        return;
      }
      final packed = _packedGearList();
      final gearWrites = _gearWrites(session, packed);
      // Awaited together, so a failed equipment read is caught below even
      // while the packed gear is still being read.
      final (gear, inventory) = await (
        packed.currentOrRead(session),
        ref.read(allEquipmentProvider.future),
      ).wait;
      if (gear == null) return;
      final available = [
        for (final equipment in inventory)
          if (equipment.id == gearId && !equipment.isOutsideKit) equipment,
      ];
      if (session.isDisposed || available.isEmpty) return;
      if (isDone) {
        await gearWrites.pack(available);
      } else {
        await gearWrites.unpack(gearId);
      }
    } catch (e, stackTrace) {
      _log.error(
        'Failed to tick a trip checklist item from the locked page',
        error: e,
        stackTrace: stackTrace,
      );
      _showTryAgain(session);
    }
  }

  Widget _buildList(
    BuildContext context,
    List<domain.TripChecklist> checklists, {
    TripChecklistsHeld? held,
    Map<String, bool> packedStates = const {},
    void Function(String, bool)? onTogglePacked,
    void Function(String, bool)? onAddGear,
    void Function(TripChecklistItem, bool)? onLockedToggle,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (checklists.isEmpty) _buildEmptyState(context),
        for (var i = 0; i < checklists.length; i++)
          TripChecklistBlock(
            // A tile reads initiallyExpanded only when it is first built, and
            // the new row usually reaches this list before the write that
            // made it returns. Keying on the flag rebuilds that one block
            // when it flips, so it opens whichever came first.
            key: ValueKey((
              checklists[i].id,
              _justCreatedChecklistIds.contains(checklists[i].id),
            )),
            trip: widget.trip,
            checklist: checklists[i],
            initiallyExpanded:
                _justCreatedChecklistIds.contains(checklists[i].id) ||
                _tickedOpenChecklistIds.contains(checklists[i].id),
            held: held,
            writes: _writes,
            packedStates: packedStates,
            onTogglePacked: onTogglePacked,
            onLockedToggle: onLockedToggle,
            onAddGear: onAddGear == null
                ? null
                : (fromSet) => onAddGear(checklists[i].id, fromSet),
            onMoveUp: i == 0 ? null : () => _moveChecklist(checklists, i, -1),
            onMoveDown: i == checklists.length - 1
                ? null
                : () => _moveChecklist(checklists, i, 1),
          ),
        if (_writes != null) _buildAddChecklistPlaceholder(context),
      ],
    );
  }

  Future<void> _addGear(
    EditSession<Trip> editing,
    HeldTripChecklistWrites writes,
    String checklistId,
    Set<String> plannedIds, {
    required bool fromSet,
  }) async {
    final items = await showModalBottomSheet<List<EquipmentItem>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (_, scrollController) => fromSet
            ? EquipmentSetPickerSheet(
                scrollController: scrollController,
                title: sheetContext.l10n.checklists_addGearSet,
                requireGear: true,
                appliesWeights: false,
                appliesCylinders: false,
                onSetSelected: (_, items) =>
                    Navigator.of(sheetContext).pop(items),
              )
            : EquipmentPickerSheet(
                scrollController: scrollController,
                selectedEquipmentIds: plannedIds,
                // As the Gear tab's Add offers it: a packed assembly takes
                // its parts along, and spares would bury the gear itself.
                hideSpare: true,
                hideAssemblyParts: true,
                onEquipmentConfirmed: (items) =>
                    Navigator.of(sheetContext).pop(items),
              ),
      ),
    );
    if (!mounted || !identical(widget.editing, editing) || items == null) {
      return;
    }
    try {
      final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
      if (!mounted || !identical(widget.editing, editing)) return;
      final ids = diverId == null
          ? items.map((item) => item.id).toSet()
          : await ref
                .read(equipmentRepositoryProvider)
                .visibleIdsAmong(items.map((item) => item.id), diverId);
      if (!mounted || !identical(widget.editing, editing)) return;
      final result = writes.addGear(
        checklistId,
        items.where((item) => ids.contains(item.id)),
      );
      // Said every time, "nothing new" too: a pick that only repeated
      // planned gear, or only held cylinders, otherwise looks ignored.
      final l10n = context.l10n;
      final added = l10n.checklists_apply_success(result.added);
      showChecklistSnackBar(
        ScaffoldMessenger.of(context),
        result.cylinders == 0
            ? added
            : '$added ${l10n.checklists_addGear_cylindersOnGearTab}',
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to add gear to a trip checklist',
        error: e,
        stackTrace: stackTrace,
      );
      _showTryAgain(editing);
    }
  }

  void _showTryAgain(EditSession<Trip> editing) {
    if (!mounted || !identical(widget.editing, editing)) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.l10n.common_error_tryAgain)));
  }

  Widget _buildEmptyState(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        // A trip not dated yet is still being planned (issue #5287).
        !widget.trip.hasDates || widget.trip.isUpcoming
            ? context.l10n.checklists_noChecklists_upcoming
            : context.l10n.checklists_noChecklists_past,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  /// The row that is always present at the end of the list, with the same
  /// "pick a template" overflow menu every checklist block has, plus "New
  /// checklist..." for one with no template behind it. Picking either here
  /// creates a new checklist rather than acting on an existing one.
  Widget _buildAddChecklistPlaceholder(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: const Icon(Icons.add),
        title: Text(context.l10n.checklists_addChecklist),
        trailing: PopupMenuButton<String>(
          key: _addMenuKey,
          onSelected: (value) {
            switch (value) {
              case 'apply':
                _addChecklistFromTemplate();
              case 'new':
                _createBlankChecklist();
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              value: 'apply',
              child: Text(context.l10n.checklists_menu_applyTemplate),
            ),
            PopupMenuItem(
              value: 'new',
              child: Text(context.l10n.checklists_menu_newChecklist),
            ),
          ],
        ),
        onTap: () => _addMenuKey.currentState?.showButtonMenu(),
      ),
    );
  }

  void _markJustCreated(String checklistId) {
    setState(
      () =>
          _justCreatedChecklistIds = {..._justCreatedChecklistIds, checklistId},
    );
  }

  Future<void> _createBlankChecklist() async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => ChecklistNameDialog(
        title: context.l10n.checklists_newChecklist_title,
      ),
    );
    if (name == null || !mounted) return;
    final checklist = await _writes!.createChecklist(name);
    if (!mounted) return;
    _markJustCreated(checklist.id);
  }

  Future<void> _addChecklistFromTemplate() async {
    final templateId = await showTemplatePickerSheet(context: context);
    if (templateId == null || !mounted) return;

    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);

    final template = await ref.read(
      checklistTemplateProvider(templateId).future,
    );
    if (!mounted) return;
    if (template == null) {
      showChecklistSnackBar(messenger, l10n.checklists_apply_templateGone);
      return;
    }

    // Read up front: ref is unusable once the panel unmounts, and the
    // create and apply below must finish together even if the diver leaves.
    final writes = _writes;
    if (writes == null) return;
    final checklist = await writes.createChecklist(template.name);
    final ({int added, int skipped}) result;
    try {
      result = await writes.applyTemplate(
        templateId: templateId,
        checklistId: checklist.id,
      );
    } catch (e) {
      // Nothing was applied, so drop the checklist this just created rather
      // than leaving an empty, template-named orphan the diver would have to
      // notice and remove by hand.
      await writes.deleteChecklist(checklist.id);
      if (!mounted) return;
      // A StateError means the template vanished between the read above and
      // here (a concurrent sync, say). The repository has logged anything
      // else.
      showChecklistSnackBar(
        messenger,
        e is StateError
            ? l10n.checklists_apply_templateGone
            : l10n.common_error_tryAgain,
      );
      return;
    }
    if (!mounted) return;
    _markJustCreated(checklist.id);
    showChecklistSnackBar(
      messenger,
      l10n.checklists_apply_success(result.added),
    );
  }

  Future<void> _moveChecklist(
    List<domain.TripChecklist> checklists,
    int index,
    int delta,
  ) async {
    final orderedIds = checklists.map((c) => c.id).toList();
    final moved = orderedIds.removeAt(index);
    orderedIds.insert(index + delta, moved);
    await _writes!.reorderChecklists(orderedIds);
  }
}
