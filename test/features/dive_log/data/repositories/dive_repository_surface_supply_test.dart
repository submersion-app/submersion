import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' as rows;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_child_row_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/bulk_edit_request.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// Every write path stores a Surface Supply row with no cylinder data
/// (issue #5753): a hose has no size, material, pressures or gear.
void main() {
  late DiveRepository repo;

  setUp(() async {
    await setUpTestDatabase();
    repo = DiveRepository();
  });
  tearDown(tearDownTestDatabase);

  rows.AppDatabase db() => DatabaseService.instance.database;

  Future<rows.DiveTank> stored(String id) =>
      (db().select(db().diveTanks)..where((t) => t.id.equals(id))).getSingle();

  void expectEmpty(rows.DiveTank t) {
    expect(t.tankRole, 'surfaceSupply');
    expect(t.volume, isNull);
    expect(t.workingPressure, isNull);
    expect(t.startPressure, isNull);
    expect(t.endPressure, isNull);
    expect(t.tankMaterial, isNull);
    expect(t.presetName, isNull);
  }

  const cylinder = DiveTank(
    id: 't1',
    volume: 12,
    workingPressure: 232,
    startPressure: 200,
    endPressure: 50,
    material: TankMaterial.steel,
    presetName: 'hp100',
    gasMix: GasMix(o2: 32),
  );

  test('createDive stores a hose row empty', () async {
    await repo.createDive(
      createTestDiveWithBottomTime(
        id: 'd1',
      ).copyWith(tanks: [cylinder.copyWith(role: TankRole.surfaceSupply)]),
    );
    final row = await stored('t1');
    expectEmpty(row);
    // The gas is the hose's own.
    expect(row.o2Percent, 32);
  });

  test('updateDive clears a row changed to Surface Supply', () async {
    await repo.createDive(
      createTestDiveWithBottomTime(id: 'd1').copyWith(tanks: [cylinder]),
    );
    final loaded = (await repo.getDiveById('d1'))!;
    await repo.updateDive(
      loaded.copyWith(
        tanks: [loaded.tanks.single.copyWith(role: TankRole.surfaceSupply)],
      ),
    );
    expectEmpty(await stored('t1'));
  });

  test('a tank added as a hose on update is stored empty', () async {
    await repo.createDive(createTestDiveWithBottomTime(id: 'd1'));
    final loaded = (await repo.getDiveById('d1'))!;
    await repo.updateDive(
      loaded.copyWith(
        tanks: [
          ...loaded.tanks,
          cylinder.copyWith(id: 't9', role: TankRole.surfaceSupply),
        ],
      ),
    );
    expectEmpty(await stored('t9'));
  });

  test('setTankRoles to Surface Supply clears the size', () async {
    await repo.createDive(
      createTestDiveWithBottomTime(id: 'd1').copyWith(tanks: [cylinder]),
    );
    await repo.setTankRoles(['t1'], TankRole.surfaceSupply);
    expectEmpty(await stored('t1'));
  });

  test('bulk role change clears the size', () async {
    await repo.createDive(
      createTestDiveWithBottomTime(id: 'd1').copyWith(tanks: [cylinder]),
    );
    await repo.bulkUpdateTankSpecs(
      ['d1'],
      const DiveTank(id: '', role: TankRole.surfaceSupply),
      const {TankSpecField.role},
    );
    expectEmpty(await stored('t1'));
  });

  test('bulk spec edit skips cylinder columns on a hose row', () async {
    await repo.createDive(
      createTestDiveWithBottomTime(id: 'd1').copyWith(
        tanks: [
          cylinder.copyWith(role: TankRole.surfaceSupply),
          cylinder.copyWith(id: 't2', volume: 11.1),
        ],
      ),
    );
    await repo.bulkUpdateTankSpecs(
      ['d1'],
      const DiveTank(id: '', volume: 15, workingPressure: 300),
      const {TankSpecField.volume, TankSpecField.workingPressure},
    );
    expectEmpty(await stored('t1'));
    expect((await stored('t2')).volume, 15);
  });

  test('bulk spec edit leaves an empty hose row unwritten', () async {
    // Nothing on the hose changes, so it is not rewritten, marked for
    // sync, or counted as a changed dive.
    await repo.createDive(
      createTestDiveWithBottomTime(
        id: 'd1',
      ).copyWith(tanks: [cylinder.copyWith(role: TankRole.surfaceSupply)]),
    );
    await db().delete(db().syncRecords).go();

    final changed = await repo.bulkUpdateTankSpecs(
      ['d1'],
      const DiveTank(id: '', volume: 15),
      const {TankSpecField.volume},
    );

    expect(changed, 0);
    expect(
      (await db().select(db().syncRecords).get()).where(
        (r) => r.entityType == 'diveTanks',
      ),
      isEmpty,
    );
  });

  test('bulkAddTanks stores a hose empty', () async {
    await repo.createDive(createTestDiveWithBottomTime(id: 'd1'));
    await repo.bulkAddTanks(
      ['d1'],
      [cylinder.copyWith(role: TankRole.surfaceSupply)],
    );
    final hose = (await db().select(db().diveTanks).get()).singleWhere(
      (t) => t.tankRole == 'surfaceSupply',
    );
    expectEmpty(hose);
  });

  test('a child row write (agent access) obeys the rule', () async {
    await repo.createDive(
      createTestDiveWithBottomTime(id: 'd1').copyWith(tanks: [cylinder]),
    );
    final child = DiveChildRowRepository();
    await child.updateTank(
      't1',
      const rows.DiveTanksCompanion(tankRole: Value('surfaceSupply')),
    );
    expectEmpty(await stored('t1'));

    // A later size write onto the hose stores nothing either.
    await child.updateTank(
      't1',
      const rows.DiveTanksCompanion(volume: Value(10)),
    );
    expectEmpty(await stored('t1'));

    final added = await child.addTank(
      'd1',
      const rows.DiveTanksCompanion(
        tankRole: Value('surfaceSupply'),
        volume: Value(10),
        startPressure: Value(200),
      ),
    );
    expectEmpty(await stored(added));
  });
}
