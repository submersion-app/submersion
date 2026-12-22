import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/bulk_dive_edit_service.dart';
import 'package:submersion/features/dive_log/domain/entities/bulk_edit_request.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';

import '../../../../helpers/test_database.dart';

/// Cylinders put on in bulk carry their regulators into each dive's gear,
/// as a regulator chosen on the dive page does (issue #5508), and undo takes
/// them off again.
void main() {
  late AppDatabase db;
  late BulkDiveEditService service;
  late DiveRepository diveRepo;

  setUp(() async {
    db = await setUpTestDatabase();
    diveRepo = DiveRepository();
    service = BulkDiveEditService(
      diveRepo,
      BuddyRepository(),
      SpeciesRepository(),
    );
    for (final id in ['d1', 'd2']) {
      await diveRepo.createDive(
        domain.Dive(id: id, dateTime: DateTime(2026, 1, 1), notes: ''),
      );
    }
    await db.customStatement(
      'INSERT INTO equipment (id, name, type, created_at, updated_at) '
      "VALUES ('reg1', 'Reg 1', 'regulator', 0, 0), "
      "('reg2', 'Reg 2', 'regulator', 0, 0), ('bcd', 'BCD', 'bcd', 0, 0)",
    );
  });

  tearDown(tearDownTestDatabase);

  Future<List<String>> gearOf(String diveId) async => [
    for (final r
        in await db
            .customSelect(
              'SELECT equipment_id FROM dive_equipment '
              'WHERE dive_id = ? ORDER BY equipment_id',
              variables: [Variable.withString(diveId)],
            )
            .get())
      r.read<String>('equipment_id'),
  ];

  final withRegulators = const domain.DiveTank(
    id: '',
    volume: 12,
  ).withRegulators(['reg1', 'reg2']);

  for (final mode in [BulkCollectionMode.add, BulkCollectionMode.replace]) {
    test(
      'cylinders put on by ${mode.name} put their regulators on the gear',
      () async {
        await service.apply(
          BulkEditRequest(
            diveIds: const ['d1', 'd2'],
            ops: [
              TanksOp(mode: mode, tanks: [withRegulators]),
            ],
          ),
        );

        expect(await gearOf('d1'), ['reg1', 'reg2']);
        expect(await gearOf('d2'), ['reg1', 'reg2']);
      },
    );
  }

  test('only the dives that took the cylinders get the regulators', () async {
    await diveRepo.bulkAddTank(['d2'], const domain.DiveTank(id: ''));

    await service.apply(
      BulkEditRequest(
        diveIds: const ['d1', 'd2'],
        ops: [
          TanksOp(
            mode: BulkCollectionMode.add,
            tanks: [withRegulators],
            onlyIfEmpty: true,
          ),
        ],
      ),
    );

    expect(await gearOf('d1'), ['reg1', 'reg2']);
    expect(await gearOf('d2'), isEmpty);
  });

  test('gear already on a dive stays, and undo puts the gear back', () async {
    await diveRepo.bulkAddEquipment(['d1'], ['bcd', 'reg1']);

    final snapshot = await service.apply(
      BulkEditRequest(
        diveIds: const ['d1'],
        ops: [
          TanksOp(mode: BulkCollectionMode.add, tanks: [withRegulators]),
        ],
      ),
    );
    expect(await gearOf('d1'), ['bcd', 'reg1', 'reg2']);

    await service.undo(snapshot);
    expect(await gearOf('d1'), ['bcd', 'reg1']);
  });

  test('an extra regulator no longer in the library is left out, and the '
      'edit still lands', () async {
    await service.apply(
      BulkEditRequest(
        diveIds: const ['d1'],
        ops: [
          TanksOp(
            mode: BulkCollectionMode.add,
            tanks: [
              const domain.DiveTank(id: '').withRegulators(['reg1', 'gone']),
            ],
          ),
        ],
      ),
    );

    expect(await gearOf('d1'), ['reg1']);
  });

  test('a regulator the same edit takes off the gear stays off', () async {
    await diveRepo.bulkAddEquipment(['d1'], ['reg1']);

    await service.apply(
      BulkEditRequest(
        diveIds: const ['d1'],
        ops: [
          const EquipmentOp(
            mode: BulkCollectionMode.remove,
            equipmentIds: ['reg1'],
          ),
          TanksOp(mode: BulkCollectionMode.add, tanks: [withRegulators]),
        ],
      ),
    );

    expect(await gearOf('d1'), ['reg2']);
  });

  test('cylinders with no regulator leave the gear alone', () async {
    final snapshot = await service.apply(
      const BulkEditRequest(
        diveIds: ['d1'],
        ops: [
          TanksOp(
            mode: BulkCollectionMode.add,
            tanks: [domain.DiveTank(id: '', volume: 12)],
          ),
        ],
      ),
    );

    expect(await gearOf('d1'), isEmpty);
    expect(snapshot.priorGear, isNull);
  });
}
