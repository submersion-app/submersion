import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/utils/assembly_card_entries.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_list_rows.dart';

EquipmentItem _item(String id) =>
    EquipmentItem(id: id, name: id, type: EquipmentType.other);

EquipmentItemRow _row(
  String id, {
  int depth = 0,
  bool assembly = false,
  bool open = false,
}) => EquipmentItemRow(
  item: _item(id),
  depth: depth,
  foldKey: assembly ? 'asm:$id' : null,
  isExpanded: open,
  partCount: assembly ? 1 : 0,
);

/// Describes [entries] as `S <row>` for a row of its own and
/// `C <head>[<parts>]` for an assembly's card.
List<String> _describe(List<EquipmentListEntry> entries) => [
  for (final entry in entries)
    switch (entry) {
      EquipmentSingleEntry(:final row) => 'S $row',
      EquipmentAssemblyCardEntry(:final head, :final parts) =>
        'C $head${parts.isEmpty ? '' : parts}',
    },
];

/// The Equipment list's card views draw an assembly and its parts as one
/// card (issue #5869).
void main() {
  test('rows with no assembly stay one entry each', () {
    final rows = <EquipmentListRow>[
      const EquipmentTypeHeadingRow(
        type: EquipmentType.fins,
        foldKey: 'type:fins',
        parentKey: null,
        items: [],
        isExpanded: true,
      ),
      _row('fins'),
      _row('mask'),
    ];
    expect(_describe(groupAssemblyCards(rows)), ['S 0', 'S 1', 'S 2']);
  });

  test('a folded assembly is a card with no part rows', () {
    final rows = [_row('fins'), _row('reg', assembly: true)];
    expect(_describe(groupAssemblyCards(rows)), ['S 0', 'C 1']);
  });

  test('an open assembly takes the part rows under it', () {
    final rows = [
      _row('reg', assembly: true, open: true),
      _row('first', depth: 1),
      _row('second', depth: 1),
      _row('mask'),
    ];
    expect(_describe(groupAssemblyCards(rows)), ['C 0[1, 2]', 'S 3']);
  });

  test('a nested assembly and its parts stay in the outer card', () {
    final rows = [
      _row('ccr', assembly: true, open: true),
      _row('head', depth: 1, assembly: true, open: true),
      _row('cell', depth: 2),
      _row('scrubber', depth: 1),
      _row('ccr2', assembly: true),
    ];
    expect(_describe(groupAssemblyCards(rows)), ['C 0[1, 2, 3]', 'C 4']);
  });

  test('a heading ends a card', () {
    final rows = <EquipmentListRow>[
      _row('reg', assembly: true, open: true),
      _row('first', depth: 1),
      const EquipmentTypeHeadingRow(
        type: EquipmentType.mask,
        foldKey: 'type:mask',
        parentKey: null,
        items: [],
        isExpanded: true,
      ),
      _row('mask'),
    ];
    expect(_describe(groupAssemblyCards(rows)), ['C 0[1]', 'S 2', 'S 3']);
  });

  test('a part row with no card above it stands alone', () {
    // Not a layout the walk produces; drawn rather than dropped.
    final rows = [_row('stray', depth: 1), _row('fins')];
    expect(_describe(groupAssemblyCards(rows)), ['S 0', 'S 1']);
  });
}
