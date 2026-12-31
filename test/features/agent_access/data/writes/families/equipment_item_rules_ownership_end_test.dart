import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/agent_access/data/writes/families/equipment_item_rules.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// An agent's status change moves the end of ownership as the editor does
/// (issue #5588).
void main() {
  final gone = DateTime(2010, 2, 1);
  final end = EquipmentAttribute.curated(
    equipmentId: 'e1',
    key: EquipmentAttrKeys.ownershipEndDate,
    valueNum: gone.millisecondsSinceEpoch.toDouble(),
  );
  const owned = EquipmentItem(
    id: 'e1',
    name: 'Reg',
    type: EquipmentType.regulator,
  );
  final retired = EquipmentItem(
    id: 'e1',
    name: 'Reg',
    type: EquipmentType.regulator,
    status: EquipmentStatus.retired,
    isActive: false,
    attributes: [end],
  );

  test('selling an item records today', () {
    final next = nextItem(owned, {'status': 'sold'});
    final now = DateTime.now();
    expect(next.ownershipEndDate, DateTime(now.year, now.month, now.day));
  });

  test('bringing it back clears the date', () {
    final next = nextItem(retired, {'status': 'active'});
    expect(next.ownershipEndDate, isNull);
  });

  test('from Retired to Sold the date is today (issue #6254)', () {
    final next = nextItem(retired, {'status': 'sold'});
    final now = DateTime.now();
    expect(next.ownershipEndDate, DateTime(now.year, now.month, now.day));
  });

  test('from Retired to Lost the date stays', () {
    final next = nextItem(retired, {'status': 'lost'});
    expect(next.ownershipEndDate, gone);
  });

  test('an edit that leaves the status alone changes nothing', () {
    final next = nextItem(retired, {'notes': 'Sold to a friend'});
    expect(next.ownershipEndDate, gone);
  });

  test('gear created as sold stays undated rather than sold today', () {
    const blank = EquipmentItem(
      id: '',
      name: 'MK10',
      type: EquipmentType.regulator,
    );
    final next = nextItem(blank, {'status': 'sold'});
    expect(next.status, EquipmentStatus.sold);
    expect(next.ownershipEndDate, isNull);
  });

  test('a stale date on gear still owned gives way to today', () {
    final stale = owned.copyWith(attributes: [end]);
    final next = nextItem(stale, {'status': 'retired'});
    final now = DateTime.now();
    expect(next.ownershipEndDate, DateTime(now.year, now.month, now.day));
  });

  test('attributes the agent writes itself win', () {
    final next = nextItem(owned, {'status': 'sold', 'attributes': '[]'});
    expect(next.ownershipEndDate, isNull);
  });
}
