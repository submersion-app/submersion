import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/test_database.dart';

/// Issue #5582. A switch logged before v436 can be a file's starting gas
/// stored at the first sample, which the rung removed from every live dive,
/// so a revert that puts one back has to remove it as the rung did.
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

  Future<Set<String>> switchIds() async => {
    for (final row in await db.select(db.gasSwitches).get()) row.id,
  };

  setUp(() async {
    db = await setUpTestDatabase();
    SyncClock.instance.configure(nodeId: 'node-test', now: () => 5000);
    service = ChangeLogRevertService(afterDiveWrites: (_) {});
    await insertDiver(db, 'me');
    await insertDive(db, 'dive', diverId: 'me');
    await db
        .into(db.diveTanks)
        .insert(DiveTanksCompanion.insert(id: 'air', diveId: 'dive'));
    for (final (id, at) in [('start', 10), ('later', 1200)]) {
      await db
          .into(db.gasSwitches)
          .insert(
            GasSwitchesCompanion.insert(
              id: id,
              diveId: 'dive',
              tankId: 'air',
              timestamp: at,
              createdAt: 0,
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

  test('a dive deleted before v436 comes back without its starting '
      'switch', () async {
    await DiveRepository().deleteDive('dive');
    final operation = await newestOperation();
    // What a build below v436 logged.
    await db.customStatement(
      'UPDATE change_log_events SET schema_version = 434',
    );

    final result = await service.execute(
      await service.planOperation(operation),
    );

    expect(result.reverted, greaterThan(0));
    expect(await switchIds(), {'later'});
  });

  test('a dive deleted since v436 comes back as it was', () async {
    await DiveRepository().deleteDive('dive');

    final result = await service.execute(
      await service.planOperation(await newestOperation()),
    );

    expect(result.reverted, greaterThan(0));
    expect(await switchIds(), {'start', 'later'});
  });
}
