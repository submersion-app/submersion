import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_usage_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/not_owned_gear_provider.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_usage_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

class _BrokenUsage extends EquipmentUsageRepository {
  @override
  Future<Map<String, GearDiveUse>> getDiveUse({
    String? diverId,
    EquipmentStatus? status,
  }) async => throw StateError('disk full');
}

/// The gear a diver used without owning it, newest use first (issue #3326).
void main() {
  late AppDatabase db;

  setUp(() async => db = await setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  EquipmentItem item(
    String id, {
    String? name,
    EquipmentStatus status = EquipmentStatus.rental,
    bool? isActive,
  }) => EquipmentItem(
    id: id,
    name: name ?? id,
    type: EquipmentType.bcd,
    status: status,
    isActive: isActive ?? status == EquipmentStatus.active,
  );

  final gear = [
    item('b', name: 'bravo'),
    item('nov', name: 'Used in November'),
    item('a', name: 'Alpha'),
    item('dec', name: 'Used in December'),
    item('mine', status: EquipmentStatus.active),
    // With the diver's own gear, where the pickers find it.
    item('kept', isActive: true),
    item('wish', status: EquipmentStatus.wanted),
    item('old', status: EquipmentStatus.retired),
  ];

  Future<void> usedOn(
    DateTime day,
    String itemId, {
    bool planned = false,
  }) async {
    final diveId = 'dive-$itemId-${day.month}';
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: diveId,
            diveDateTime: day.millisecondsSinceEpoch,
            createdAt: 1,
            updatedAt: 1,
            isPlanned: Value(planned),
          ),
        );
    await db
        .into(db.diveEquipment)
        .insert(
          DiveEquipmentCompanion.insert(diveId: diveId, equipmentId: itemId),
        );
  }

  Future<ProviderContainer> container({EquipmentUsageRepository? usage}) async {
    final c = ProviderContainer(
      overrides: [
        ...await getBaseOverrides(),
        allEquipmentProvider.overrideWith((ref) async => gear),
        if (usage != null)
          equipmentUsageRepositoryProvider.overrideWithValue(usage),
      ].cast(),
    );
    addTearDown(c.dispose);
    return c;
  }

  test('newest use first, then never used by name', () async {
    for (final e in gear) {
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: e.id,
              name: e.name,
              type: 'bcd',
              status: Value(e.status.name),
              createdAt: 1,
              updatedAt: 1,
            ),
          );
    }
    await usedOn(DateTime.utc(2026, 11, 1), 'nov');
    await usedOn(DateTime.utc(2026, 10, 1), 'dec');
    await usedOn(DateTime.utc(2026, 12, 3), 'dec');
    await usedOn(DateTime.utc(2026, 12, 9), 'mine');
    // Only planned: not used yet.
    await usedOn(DateTime.utc(2027, 1, 1), 'b', planned: true);

    final list = await (await container()).read(notOwnedGearProvider.future);

    expect(
      [for (final g in list) (g.item.id, g.dives, g.lastDive)],
      [
        ('dec', 2, DateTime.utc(2026, 12, 3)),
        ('nov', 1, DateTime.utc(2026, 11, 1)),
        ('a', 0, null),
        ('b', 0, null),
      ],
    );
  });

  test('a use count that cannot be read still lists the gear', () async {
    final c = await container(usage: _BrokenUsage());

    final list = await c.read(notOwnedGearProvider.future);

    expect([for (final g in list) g.item.id], ['a', 'b', 'dec', 'nov']);
    expect(list.every((g) => g.dives == 0 && g.lastDive == null), isTrue);
  });
}
