part of 'equipment_list_content.dart';

/// Builds the card a row's item takes in the list, with an optional
/// [footer] inside it and [wrapHead] around the item's own row.
typedef _EquipmentTileBuilder =
    Widget Function(
      EquipmentItemRow row, {
      Widget? footer,
      Widget Function(Widget row)? wrapHead,
    });

/// The Equipment list's assembly cards (issue #5869): in the detailed and
/// compact views an assembly and the parts open under it are one card, the
/// assembly's own card with a fold strip and slim part rows along its
/// bottom, so a rig reads as one unit and no other row pays for a gutter.
///
/// Each part row is still its own keyboard stop and opens its own item. The
/// assembly's stop wraps only its own row: a stop around the whole card
/// would also take a tap on a part, since the outer stop hears the press
/// after the inner one and would move the cursor back to the assembly.
extension _EquipmentListAssemblyCards on _EquipmentListContentState {
  Widget _assemblyCard({
    required EquipmentItemRow head,
    required List<EquipmentItemRow> parts,
    required bool compact,
    required Set<String> collapsed,
    required bool showHoseLength,
    required bool Function(String id) isSelected,
    required Map<String, EquipmentRowLabel> labels,
    required _EquipmentTileBuilder tile,
  }) {
    final foldKey = head.foldKey!;
    final footer = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The arrow keys fold an assembly from its row; the strip is for
        // the pointer, so it is no Tab stop of its own. A press on it hands
        // the list focus on the assembly, as the press on its row does, so
        // the arrows carry on from there.
        Builder(
          builder: (context) => Listener(
            onPointerDown: (_) =>
                KeyboardListNavigator.focusRow(context, head.navKey),
            child: ExcludeFocus(
              child: AssemblyFoldStrip(
                partNames: [for (final part in head.parts) part.name],
                isExpanded: head.isExpanded,
                onToggle: () => _toggleFold(foldKey, collapsed),
                compact: compact,
              ),
            ),
          ),
        ),
        for (final part in parts)
          _assemblyPartRow(
            part,
            collapsed: collapsed,
            showHoseLength: showHoseLength,
            isSelected: isSelected,
            detail: labels[part.item.id]?.subtitle,
          ),
      ],
    );
    return tile(
      head,
      footer: footer,
      // The hold covers the assembly's own row, not its fold strip or its
      // parts, which each hold to edit themselves.
      wrapHead: (row) => KeyboardListItem(
        navigationKey: head.navKey,
        child: _holdToEdit(head.item, row),
      ),
    );
  }

  Widget _assemblyPartRow(
    EquipmentItemRow row, {
    required Set<String> collapsed,
    required bool showHoseLength,
    required bool Function(String id) isSelected,
    String? detail,
  }) {
    final item = row.item;
    final foldKey = row.foldKey;
    return KeyboardListItem(
      navigationKey: row.navKey,
      child: AssemblyPartRow(
        item: item,
        depth: row.depth,
        isSelected: isSelected(item.id),
        onTap: () {
          _cursorNavKey = row.navKey;
          _handleRowTap(item);
        },
        isSelectionMode: _isSelectionMode,
        isChecked: _selectedIds.contains(item.id),
        onCheckChanged: (_) => _selection.toggle(item.id),
        isExpanded: foldKey == null ? null : row.isExpanded,
        onToggle: foldKey == null
            ? null
            : () => _toggleFold(foldKey, collapsed),
        detail: detail,
        showHoseLength: showHoseLength,
        // The hold covers the row, not the part's own fold chevron.
        wrapRow: (row) => _holdToEdit(item, row),
      ),
    );
  }
}
