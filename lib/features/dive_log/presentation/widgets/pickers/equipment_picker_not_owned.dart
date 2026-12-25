part of 'equipment_picker_sheet.dart';

/// How many rentals the Not owned section lists before Show all.
const _notOwnedShown = 5;

/// Gear the diver used without owning it (issue #3326): the row that adds a
/// new one, and the section that offers those used before.
mixin _PickerNotOwned on ConsumerState<EquipmentPickerSheet> {
  Map<String, EquipmentItem> get _picked;

  void _toggle(EquipmentItem item, bool checked);

  /// Set by Show all, and by a tick below the fold: made under a filter, it
  /// would be hidden once the filter clears. Lasts as long as the sheet.
  bool _allNotOwned = false;

  /// The rentals on offer, before the diver's own filter: none on the dive
  /// already. Empty while they load or cannot be read, and for a caller that
  /// does not log what a dive used.
  List<NotOwnedGear> _offeredNotOwned() => !widget.offerNotOwned
      ? const []
      : [
          for (final gear
              in ref
                      .watch(notOwnedGearProvider(widget.notOwnedDiverId))
                      .value ??
                  const <NotOwnedGear>[])
            if (!widget.selectedEquipmentIds.contains(gear.item.id) &&
                (widget.typeFilter == null ||
                    gear.item.type == widget.typeFilter))
              gear,
        ];

  /// [list] of the diver's own gear once it is read. Until then, or if it
  /// cannot be, a notice in its place: alone, or for a caller that offers
  /// gear not owned as the list's notice, since that can still be added.
  Widget _whenLoaded(
    BuildContext context,
    AsyncValue<List<EquipmentItem>> gear, {
    required Widget Function(List<EquipmentItem> gear, {Widget? notice}) list,
  }) {
    Widget instead(Widget notice) => widget.offerNotOwned
        ? list(const [], notice: Center(child: notice))
        : Center(child: notice);
    return gear.when(
      data: list,
      loading: () => instead(const CircularProgressIndicator()),
      error: (error, _) => instead(
        Text(context.l10n.diveLog_equipmentPicker_errorLoading('$error')),
      ),
    );
  }

  /// The section for [gear], what the filter left: its title, the rows, and
  /// Show all when some are held back. A filter lists every match.
  List<_PickerRow> _notOwnedRows(
    BuildContext context,
    List<NotOwnedGear> gear, {
    required bool filtered,
  }) {
    if (gear.isEmpty) return const [];
    if (!filtered &&
        gear.skip(_notOwnedShown).any((g) => _picked.containsKey(g.item.id))) {
      _allNotOwned = true;
    }
    final showAll = filtered || _allNotOwned || gear.length <= _notOwnedShown;
    return [
      _SectionRow(context.l10n.enum_equipmentStatus_rental),
      for (final g in showAll ? gear : gear.take(_notOwnedShown))
        _NotOwnedRow(g),
      if (!showAll) _ShowAllNotOwnedRow(gear.length),
    ];
  }

  /// The details after the type: what tells it from its neighbours, where it
  /// is from, and how often it was dived.
  List<String> _notOwnedDetails(
    BuildContext context,
    NotOwnedGear gear,
    List<String> labelParts,
  ) => [
    ...labelParts,
    if (gear.item.borrowedFrom case final from?)
      context.l10n.equipment_notOwned_from(from),
    if (gear.dives > 0)
      context.l10n.equipmentCondition_exposure_dives(gear.dives),
  ];

  Widget _addNotOwnedTile(BuildContext context, EquipmentType? type) {
    final colorScheme = Theme.of(context).colorScheme;
    return ListTile(
      key: const ValueKey('equipment-picker-add-not-owned'),
      leading: CircleAvatar(
        backgroundColor: colorScheme.primaryContainer,
        child: Icon(Icons.add, color: colorScheme.onPrimaryContainer),
      ),
      title: Text(context.l10n.equipment_notOwned_addTitle),
      onTap: () => _addNotOwned(type),
    );
  }

  /// Hands over the new item at once, with everything ticked so far: it was
  /// typed for this dive, so there is nothing left to choose.
  ///
  /// The add sheet can be closed before a slow save ends, and the picker with
  /// it, or another sheet opened over it. The caller closes the picker by
  /// popping the top route, which is then not the picker, so the item is only
  /// ticked: it goes on with the diver's next Add.
  Future<void> _addNotOwned(EquipmentType? type) async {
    final item = await showAddNotOwnedGearSheet(
      context,
      diverId: widget.notOwnedDiverId,
      initialType: type,
    );
    if (item == null || !mounted) return;
    // Read from the route: ModalRoute.isCurrentOf is as of the last build,
    // which is before the add sheet closed.
    if (ModalRoute.of(context)?.isCurrent == false) {
      _toggle(item, true);
      return;
    }
    widget.onEquipmentConfirmed!([..._picked.values, item]);
  }

  Widget _showAllNotOwnedTile(BuildContext context, int count) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.s8),
      child: TextButton(
        key: const ValueKey('equipment-picker-not-owned-show-all'),
        onPressed: () => setState(() => _allNotOwned = true),
        child: Text(context.l10n.diveLog_edit_suggestions_showAll(count)),
      ),
    ),
  );
}

/// "Add gear you don't own", above everything else.
class _AddNotOwnedRow extends _PickerRow {
  const _AddNotOwnedRow();
}

/// Why no gear of the diver's own is listed, as a row, since the add row and
/// the Not owned section still are.
class _EmptyRow extends _PickerRow {
  const _EmptyRow(this.message);

  final Widget message;
}

class _NotOwnedRow extends _PickerRow {
  const _NotOwnedRow(this.gear);

  final NotOwnedGear gear;
}

class _ShowAllNotOwnedRow extends _PickerRow {
  const _ShowAllNotOwnedRow(this.count);

  final int count;
}
