import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/test_database.dart';

/// Issue #5353. A cylinder logged before v430 can carry its transmitter's
/// label as its name, and `tank_name` is not a rewritten column, so a
/// revert that puts the cylinder back has to clear it as the rung did.
void main() {
  late AppDatabase db;
  late ChangeLogRevertService service;
  final repository = ChangeLogRepository();

  Future<String> newestOperation() async {
    await repository.settleAll();
    final row = await db
        .customSelect(
          'SELECT id FROM change_log_operations '
          'WHERE event_count > 0 ORDER BY last_event_id DESC LIMIT 1',
        )
        .getSingle();
    return row.read<String>('id');
  }

  Future<DiveTank> tank(String id) =>
      (db.select(db.diveTanks)..where((t) => t.id.equals(id))).getSingle();

  setUp(() async {
    db = await setUpTestDatabase();
    SyncClock.instance.configure(nodeId: 'node-test', now: () => 5000);
    service = ChangeLogRevertService(afterDiveWrites: (_) {});
    await insertDiver(db, 'me');
    await insertDive(db, 'dive', diverId: 'me');
    await db
        .into(db.transmitters)
        .insert(
          TransmittersCompanion.insert(
            id: 'swift',
            diverId: const Value('me'),
            transmitterSerial: const Value('173691'),
            label: 'Swift GPS',
            tankRole: 'backGas',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    for (final (id, name) in [('filed', 'Swift GPS'), ('mine', 'Left')]) {
      await db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion.insert(
              id: id,
              diveId: 'dive',
              // Filed by a download before v430, or chosen by the diver.
              tankName: Value(name),
              transmitterSerial: const Value('173691'),
            ),
          );
    }
    await repository.settleAll();
    await clearLog(db);
    await db.customStatement('DELETE FROM change_log_operations');
  });

  tearDown(() async {
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  test('a dive deleted before v430 comes back with its cylinder\'s '
      'transmitter label dropped and the diver\'s own name kept', () async {
    await DiveRepository().deleteDive('dive');
    final operation = await newestOperation();
    // What a build below v430 logged.
    await db.customStatement(
      'UPDATE change_log_events SET schema_version = 427',
    );

    final result = await service.execute(
      await service.planOperation(operation),
    );

    expect(result.reverted, greaterThan(0));
    expect((await tank('filed')).tankName, isNull);
    expect((await tank('mine')).tankName, 'Left');
  });

  test('a dive deleted since v430 comes back as it was: no build from then '
      'on files a label, so a name equal to one is the diver\'s', () async {
    await DiveRepository().deleteDive('dive');

    final result = await service.execute(
      await service.planOperation(await newestOperation()),
    );

    expect(result.reverted, greaterThan(0));
    expect((await tank('filed')).tankName, 'Swift GPS');
  });

  test('reverting another field of a cylinder logged before v430 leaves its '
      'name as it stands', () async {
    await db.customStatement(
      "UPDATE dive_tanks SET start_pressure = 200 WHERE id = 'filed'",
    );
    final operation = await newestOperation();
    await db.customStatement(
      'UPDATE change_log_events SET schema_version = 429',
    );

    final result = await service.execute(
      await service.planOperation(operation),
    );

    expect(result.reverted, greaterThan(0));
    final row = await tank('filed');
    expect(row.startPressure, isNull);
    expect(row.tankName, 'Swift GPS');
  });
}
