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
  String? identifier,
  String? size,
  DateTime? purchased,
}) => EquipmentItem(
  id: id,
  name: name,
  type: EquipmentType.tank,
  serialNumber: serial,
  purchaseDate: purchased,
  attributes: [
    if (identifier != null)
      EquipmentAttribute(
        id: 'id-$id',
        equipmentId: id,
        key: EquipmentAttrKeys.identifier,
        valueText: identifier,
      ),
    if (size != null)
      EquipmentAttribute(
        id: 'size-$id',
        equipmentId: id,
        key: EquipmentAttrKeys.size,
        valueText: size,
      ),
  ],
);

GearAlertName _n(String name, [List<GearMark> marks = const []]) =>
    GearAlertName(name, marks);

void main() {
  group('gearDisplayNames', () {
    test('keeps a unique name as it is', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', serial: '111'),
        _item('b', 'AL80', serial: '222'),
      ]);
      expect(names, {'a': _n('HP100'), 'b': _n('AL80')});
    });

    test('shows the diver\'s own identifier even on a unique name', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', identifier: 'P1', serial: '111'),
        _item('b', 'AL80'),
      ]);
      expect(names['a'], _n('HP100', [const GearIdentifierMark('P1')]));
      expect(names['b'], _n('AL80'));
    });

    test('identifiers that differ tell namesakes apart on their own', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', identifier: 'P1', serial: '111'),
        _item('b', 'HP100', identifier: 'P2', serial: '222'),
      ]);
      expect(names['a'], _n('HP100', [const GearIdentifierMark('P1')]));
      expect(names['b'], _n('HP100', [const GearIdentifierMark('P2')]));
    });

    test('keeps an identifier that equals a namesake\'s serial (#5622)', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', identifier: 'P1', serial: '111'),
        _item('b', 'HP100', identifier: 'P2', serial: 'P1'),
      ]);
      expect(names['a'], _n('HP100', [const GearIdentifierMark('P1')]));
      expect(names['b'], _n('HP100', [const GearIdentifierMark('P2')]));
    });

    test('adds the serial when namesakes share an identifier', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', identifier: 'P', serial: '111'),
        _item('b', 'HP100', identifier: 'p', serial: '222'),
      ]);
      expect(
        names['a'],
        _n('HP100', [
          const GearIdentifierMark('P'),
          const GearSerialMark('111'),
        ]),
      );
      expect(
        names['b'],
        _n('HP100', [
          const GearIdentifierMark('p'),
          const GearSerialMark('222'),
        ]),
      );
    });

    test('adds the serial number to same-named items', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', serial: '111'),
        _item('b', 'HP100', serial: '222'),
      ]);
      expect(names['a'], _n('HP100', [const GearSerialMark('111')]));
      expect(names['b'], _n('HP100', [const GearSerialMark('222')]));
    });

    test('groups names regardless of case and surrounding spaces', () {
      final names = gearDisplayNames([
        _item('a', 'HP100 ', serial: '111'),
        _item('b', 'hp100', serial: '222'),
      ]);
      expect(names['a'], _n('HP100', [const GearSerialMark('111')]));
      expect(names['b'], _n('hp100', [const GearSerialMark('222')]));
    });

    test('falls back to size, then purchase date, as the list does', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', serial: 'X', size: '12 L'),
        _item('b', 'HP100', serial: 'x', size: '15 L'),
        _item('c', 'AL80', purchased: DateTime(2024, 3, 1)),
        _item('d', 'AL80', purchased: DateTime(2025, 6, 2)),
      ]);
      expect(names['a'], _n('HP100', [const GearSizeMark('12 L')]));
      expect(names['b'], _n('HP100', [const GearSizeMark('15 L')]));
      expect(names['c'], _n('AL80', [GearPurchasedMark(DateTime(2024, 3, 1))]));
      expect(names['d'], _n('AL80', [GearPurchasedMark(DateTime(2025, 6, 2))]));
    });

    test('moves on to the next detail only for items still alike', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', serial: '111'),
        _item('b', 'HP100', size: '12 L'),
        _item('c', 'HP100', size: '15 L'),
      ]);
      expect(names['a'], _n('HP100', [const GearSerialMark('111')]));
      expect(names['b'], _n('HP100', [const GearSizeMark('12 L')]));
      expect(names['c'], _n('HP100', [const GearSizeMark('15 L')]));
    });

    test('leaves items alike in every detail alike, with no number', () {
      final names = gearDisplayNames([
        _item('a', 'HP100'),
        _item('b', 'HP100'),
      ]);
      expect(names, {'a': _n('HP100'), 'b': _n('HP100')});
    });

    test('tells apart an item named like another item\'s one-line label', () {
      // `HP100` marked P1 and an item named `HP100 · P1` read the same on
      // one line (the status light, a screen reader).
      final names = gearDisplayNames([
        _item('a', 'HP100', identifier: 'P1', serial: '9'),
        _item('b', 'HP100 · P1', serial: '7'),
      ]);
      expect(
        names['a'],
        _n('HP100', [
          const GearIdentifierMark('P1'),
          const GearSerialMark('9'),
        ]),
      );
      expect(names['b'], _n('HP100 · P1', [const GearSerialMark('7')]));
    });

    test('ignores a blank identifier or serial', () {
      final names = gearDisplayNames([
        _item('a', 'HP100', identifier: ' ', serial: '  '),
      ]);
      expect(names, {'a': _n('HP100')});
    });

    test('trims a unique name as it trims a shared one', () {
      expect(gearDisplayNames([_item('a', ' HP100 ')]), {'a': _n('HP100')});
    });

    test('is empty for no items', () {
      expect(gearDisplayNames(const []), isEmpty);
    });
  });

  group('gearDisplayName', () {
    test('reads the map, else the trimmed name and its identifier', () {
      final item = _item('a', ' HP100 ', identifier: 'P1');
      final mapped = _n('HP100', [const GearSerialMark('1')]);
      expect(gearDisplayName(item, {'a': mapped}), mapped);
      expect(
        gearDisplayName(item, null),
        _n('HP100', [const GearIdentifierMark('P1')]),
      );
    });
  });

  group('withServiceKind', () {
    test('appends the service type', () {
      expect(withServiceKind('HP100', 'Hydro'), 'HP100 · Hydro');
    });

    test('leaves the name alone for a blank service type', () {
      expect(withServiceKind('HP100', ' '), 'HP100');
    });
  });
}
