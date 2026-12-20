import 'package:submersion/features/equipment/presentation/utils/equipment_list_rows.dart';

/// One entry of the Equipment list's scrolling list in the card views: a
/// row of its own, or an assembly's card (issue #5869).
///
/// The rows ([EquipmentRowLayout.rows]) stay one per item, so folds, the
/// keyboard stops and the reveal of a selected part work on them as before;
/// only drawing groups them.
sealed class EquipmentListEntry {
  const EquipmentListEntry();
}

/// A heading, or an item drawn as a card of its own: the index of its row.
class EquipmentSingleEntry extends EquipmentListEntry {
  const EquipmentSingleEntry(this.row);

  final int row;
}

/// An assembly and the part rows open under it, drawn as one card: the
/// assembly's row index and its parts' row indices, in list order. A folded
/// assembly has no part rows; its card still carries the fold strip.
class EquipmentAssemblyCardEntry extends EquipmentListEntry {
  const EquipmentAssemblyCardEntry({required this.head, required this.parts});

  final int head;
  final List<int> parts;
}

/// Groups [rows] into entries: each top-level assembly row with the part
/// rows after it (deeper rows, sub-assemblies and their parts included)
/// becomes one card; every other row stands alone.
List<EquipmentListEntry> groupAssemblyCards(List<EquipmentListRow> rows) {
  final entries = <EquipmentListEntry>[];
  int? head;
  final parts = <int>[];

  void closeCard() {
    final open = head;
    if (open == null) return;
    entries.add(
      EquipmentAssemblyCardEntry(head: open, parts: List.unmodifiable(parts)),
    );
    head = null;
    parts.clear();
  }

  for (final (index, row) in rows.indexed) {
    if (row is EquipmentItemRow && row.depth > 0 && head != null) {
      parts.add(index);
      continue;
    }
    closeCard();
    if (row is EquipmentItemRow && row.depth == 0 && row.foldKey != null) {
      head = index;
    } else {
      entries.add(EquipmentSingleEntry(index));
    }
  }
  closeCard();
  return List.unmodifiable(entries);
}
