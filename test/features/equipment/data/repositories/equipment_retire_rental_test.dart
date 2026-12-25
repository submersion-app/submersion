import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';

import '../../../../helpers/test_database.dart';

/// Retiring gear the diver does not own and bringing it back (issues #5838,
/// #3326): it stays Not owned while it is out of the kit, and never comes
/// back as owned gear with its service clocks on.
void main() {
  late AppDatabase db;
  late EquipmentRepository repo;

  Future<void> gear(String id, String status) => db
      .into(db.equipment)
      .insert(
        EquipmentCompanion.insert(
          id: id,
          name: id,
          type: 'wetsuit',
          createdAt: 1,
          updatedAt: 1,
          status: Value(status),
        ),
      );

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    repo = EquipmentRepository();
    await gear('hire', 'rental');
    await gear('own', 'active');
  });
  tearDown(tearDownTestDatabase);

  test('a retired rental leaves the kit and stays not owned', () async {
    await repo.retireEquipment('hire');

    final item = (await repo.getEquipmentById('hire'))!;
    expect(item.isActive, isFalse);
    expect(item.effectiveStatus, EquipmentStatus.rental);
    expect((await repo.getActiveEquipment()).map((e) => e.id), ['own']);
  });

  test('reactivated, it is a rental again', () async {
    await repo.retireEquipment('hire');
    await repo.reactivateEquipment('hire');

    final item = (await repo.getEquipmentById('hire'))!;
    expect(item.isActive, isTrue);
    expect(item.status, EquipmentStatus.rental);
  });

  test('owned gear still retires to Retired and comes back Active', () async {
    await repo.retireEquipment('own');
    expect(
      (await repo.getEquipmentById('own'))!.status,
      EquipmentStatus.retired,
    );

    await repo.reactivateEquipment('own');
    expect(
      (await repo.getEquipmentById('own'))!.status,
      EquipmentStatus.active,
    );
  });
}
