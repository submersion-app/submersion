import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/legacy_owner_columns.dart';
import 'package:submersion/core/database/open_check/open_check_store.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_repair/repair_debt.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/test_database.dart';

/// Issue #6053. A record an older build logged returns in the shape it had
/// then, and a healthy launch no longer brings it up to date by itself. Media
/// deleted before v433 holds its owner in the old single column, and a revert
/// writes it before the dive it names, so the fold trigger finds no owner.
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

  setUp(() async {
    db = await setUpTestDatabase();
    SyncClock.instance.configure(nodeId: 'node-test', now: () => 5000);
    service = ChangeLogRevertService(afterDiveWrites: (_) {});
    // A build below v433 had no fold triggers and kept the owner column.
    await db.customStatement('DROP TRIGGER media_owner_fold_i');
    await db.customStatement('DROP TRIGGER media_owner_fold_u');
    await insertDiver(db, 'me');
    await insertDive(db, 'dive', diverId: 'me');
    await db
        .into(db.media)
        .insert(
          MediaCompanion.insert(
            id: 'photo',
            legacyDiveId: const Value('dive'),
            filePath: '',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await repository.settleAll();
    await clearLog(db);
    await db.customStatement('DELETE FROM change_log_operations');
  });

  tearDown(() async {
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  test('a photo deleted with its dive before v433 comes back on '
      'it', () async {
    await ChangeLogScope.bulk(
      db,
      label: ChangeLogLabels.bulkDelete,
      body: () async {
        await db.customStatement("DELETE FROM media WHERE id = 'photo'");
        await DiveRepository().deleteDive('dive');
      },
    );
    await assertLegacyOwnerTriggers(db);
    await db.customStatement(
      'UPDATE change_log_events SET schema_version = 432',
    );
    await OpenCheckStore.setRepairsOwed(db, false);

    final result = await service.execute(
      await service.planOperation(await newestOperation()),
    );

    expect(result.reverted, greaterThan(1));
    expect((await OpenCheckStore.read(db)).repairsOwed, isTrue);

    await (await RepairDebt.begin(db)).settle();
    final links = await db.select(db.mediaOwnerLinks).get();
    expect([for (final l in links) (l.mediaId, l.diveId)], [('photo', 'dive')]);
    final photo = await db.select(db.media).getSingle();
    expect(photo.legacyDiveId, isNull);
  });

  test('undoing a repair an older build made owes nothing', () async {
    // The repairs would make the undone corrections again.
    await assertLegacyOwnerTriggers(db);
    await ChangeLogScope.bulk(
      db,
      label: ChangeLogLabels.databaseRepair,
      body: () => DiveRepository().deleteDive('dive'),
    );
    await db.customStatement(
      'UPDATE change_log_events SET schema_version = 432',
    );
    await OpenCheckStore.setRepairsOwed(db, false);

    final result = await service.execute(
      await service.planOperation(await newestOperation()),
    );

    expect(result.reverted, greaterThan(0));
    expect((await OpenCheckStore.read(db)).repairsOwed, isFalse);
  });

  test('a dive this build deleted comes back owing nothing', () async {
    await assertLegacyOwnerTriggers(db);
    await DiveRepository().deleteDive('dive');
    await OpenCheckStore.setRepairsOwed(db, false);

    final result = await service.execute(
      await service.planOperation(await newestOperation()),
    );

    expect(result.reverted, greaterThan(0));
    expect((await OpenCheckStore.read(db)).repairsOwed, isFalse);
  });
}
