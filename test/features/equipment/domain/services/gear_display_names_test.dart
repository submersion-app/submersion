import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/gear_display_names.dart';

EquipmentItem _item(
  String id,
  String name, {
  String? serial,
  String? brand,
  String? model,
  String? identifier,
  DateTime? createdAt,
}) => EquipmentItem(
  id: id,
  name: name,
  type: EquipmentType.tank,
  serialNumber: serial,
  brand: brand,
  model: model,
  createdAt: createdAt,
  attributes: [
    if (identifier != null)
      EquipmentAttribute(
        id: 'attr-$id',
        equipmentId: id,
        key: EquipmentAttrKeys.identifier,
        valueText: identifier,
      ),
  ],
);

void main() {
  group('gearDisplayNames', () {
    test('keeps a unique name as it is', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', serial: '111'),
        _item('b', 'AL80', serial: '222'),
      ]);
      expect(names, {'a': 'HP100', 'b': 'AL80'});
    });

    test('shows the diver\'s own identifier even on a unique name', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', identifier: 'P1', serial: '111'),
        _item('b', 'AL80'),
      ]);
      expect(names, {'a': 'HP100 · P1', 'b': 'AL80'});
    });

    test('prefers the identifier to the serial number on namesakes', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', identifier: 'P1', serial: '111'),
        _item('b', 'HP100', identifier: 'P2', serial: '222'),
      ]);
      expect(names, {'a': 'HP100 · P1', 'b': 'HP100 · P2'});
    });

    test('skips an identifier the namesakes share', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', identifier: 'P', serial: '111'),
        _item('b', 'HP100', identifier: 'p', serial: '222'),
      ]);
      expect(names, {'a': 'HP100 · 111', 'b': 'HP100 · 222'});
    });

    test('never gives two namesakes the same mark from different fields', () {
      final names = gearDisplayNames([
        _item(
          'a',
          'HP100',
          identifier: 'P1',
          serial: '111',
          createdAt: DateTime(2026, 1),
        ),
        _item('b', 'HP100', serial: 'p1', createdAt: DateTime(2026, 2)),
      ]);
      expect(names, {'a': 'HP100 · 111', 'b': 'HP100 #1'});
    });

    test('counts a value an item repeats across its own fields once', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', identifier: 'P1', serial: 'P1'),
        _item('b', 'HP100', identifier: 'P2'),
      ]);
      expect(names, {'a': 'HP100 · P1', 'b': 'HP100 · P2'});
    });

    test('ignores a blank identifier', () {
      final names = gearDisplayNames([_item('a', 'HP100', identifier: ' ')]);
      expect(names, {'a': 'HP100'});
    });

    test('adds the serial number to same-named items', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', serial: '111'),
        _item('b', 'HP100', serial: '222'),
      ]);
      expect(names, {'a': 'HP100 · 111', 'b': 'HP100 · 222'});
    });

    test('groups names regardless of case and surrounding spaces', () {
      final names = gearDisplayNames([
        _item('a', 'HP100 ', serial: '111'),
        _item('b', 'hp100', serial: '222'),
      ]);
      expect(names, {'a': 'HP100 · 111', 'b': 'hp100 · 222'});
    });

    test('falls back to brand and model when the serial is missing', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', brand: 'Faber', model: '12L'),
        _item('b', 'HP100', brand: 'Worthington'),
      ]);
      expect(names, {'a': 'HP100 · Faber 12L', 'b': 'HP100 · Worthington'});
    });

    test('skips a serial number the namesakes share', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', serial: 'X', brand: 'Faber'),
        _item('b', 'HP100', serial: 'x', brand: 'Worthington'),
      ]);
      expect(names, {'a': 'HP100 · Faber', 'b': 'HP100 · Worthington'});
    });

    test('numbers the namesakes by creation when nothing else differs', () {
      final names = gearDisplayNames([
        _item('c', 'HP100', createdAt: DateTime(2026, 3)),
        _item('a', 'HP100', createdAt: DateTime(2026, 5)),
        _item('b', 'HP100', createdAt: DateTime(2026, 1)),
      ]);
      expect(names, {'b': 'HP100 #1', 'c': 'HP100 #2', 'a': 'HP100 #3'});
    });

    test('orders items without a creation time last, then by id', () {
      final names = gearDisplayNames([
        _item('z', 'HP100'),
        _item('y', 'HP100'),
        _item('x', 'HP100', createdAt: DateTime(2026)),
      ]);
      expect(names, {'x': 'HP100 #1', 'y': 'HP100 #2', 'z': 'HP100 #3'});
    });

    test('orders a tie in creation time by id', () {
      final names = gearDisplayNames([
        _item('b', 'HP100', createdAt: DateTime(2026)),
        _item('a', 'HP100', createdAt: DateTime(2026)),
      ]);
      expect(names, {'a': 'HP100 #1', 'b': 'HP100 #2'});
    });

    test('puts an item without a creation time after one with it, '
        'whichever comes first in the list', () {
      for (final order in [
        [_item('a', 'HP100'), _item('b', 'HP100', createdAt: DateTime(2026))],
        [_item('b', 'HP100', createdAt: DateTime(2026)), _item('a', 'HP100')],
      ]) {
        expect(gearDisplayNames(order), {'b': 'HP100 #1', 'a': 'HP100 #2'});
      }
    });

    test('mixes identifiers inside one group as each item allows', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', serial: '111', createdAt: DateTime(2026, 1)),
        _item('b', 'HP100', brand: 'Faber', createdAt: DateTime(2026, 2)),
        _item('c', 'HP100', createdAt: DateTime(2026, 3)),
      ]);
      // Only the items that fall back to a number are numbered, so the
      // numbers start at 1 and leave no gaps.
      expect(names, {
        'a': 'HP100 · 111',
        'b': 'HP100 · Faber',
        'c': 'HP100 #1',
      });
    });

    test('skips a number that another item already goes by', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', createdAt: DateTime(2026, 1)),
        _item('b', 'HP100', createdAt: DateTime(2026, 2)),
        _item('c', 'HP100 #2', createdAt: DateTime(2026, 3)),
      ]);
      expect(names, {'a': 'HP100 #1', 'b': 'HP100 #3', 'c': 'HP100 #2'});
    });

    test('tells apart an item named like another item\'s Identifier label', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', identifier: 'P1'),
        _item('b', 'HP100 · P1', serial: '9'),
      ]);
      expect(names, {'a': 'HP100 · P1', 'b': 'HP100 · P1 · 9'});
    });

    test('numbers an item named like an Identifier label when it has no '
        'mark of its own', () {
      final names = gearDisplayNames([
        _item('b', 'hp100 · p1'),
        _item('a', 'HP100', identifier: 'P1'),
      ]);
      expect(names, {'a': 'HP100 · P1', 'b': 'hp100 · p1 #1'});
    });

    test('never gives two unique names the same Identifier label', () {
      final names = gearDisplayNames([
        _item('a', 'A', identifier: 'B · C', createdAt: DateTime(2026, 1)),
        _item('b', 'A · B', identifier: 'C', createdAt: DateTime(2026, 2)),
      ]);
      expect(names['a'], 'A · B · C');
      expect(names['b'], isNot('A · B · C'));
      expect(names.values.toSet(), hasLength(2));
    });

    test('trims a unique name as it trims a shared one', () {
      expect(gearDisplayNames([_item('a', ' HP100 ')]), {'a': 'HP100'});
    });

    test('ignores a blank serial number', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', serial: '  ', createdAt: DateTime(2026, 1)),
        _item('b', 'HP100', serial: '', createdAt: DateTime(2026, 2)),
      ]);
      expect(names, {'a': 'HP100 #1', 'b': 'HP100 #2'});
    });

    test('is empty for no items', () {
      expect(gearDisplayNames(const []), isEmpty);
    });
  });

  group('gearDisplayName', () {
    test('reads the map, else the plain name', () {
      final item = _item('a', 'HP100');
      expect(gearDisplayName(item, {'a': 'HP100 · 1'}), 'HP100 · 1');
      expect(gearDisplayName(item, const {}), 'HP100');
      expect(gearDisplayName(item, null), 'HP100');
    });
  });

  group('withServiceKind', () {
    test('appends the service type', () {
      expect(withServiceKind('HP100 · 1', 'Hydro'), 'HP100 · 1 · Hydro');
    });

    test('leaves the name alone for a blank service type', () {
      expect(withServiceKind('HP100', ' '), 'HP100');
    });
  });
}
