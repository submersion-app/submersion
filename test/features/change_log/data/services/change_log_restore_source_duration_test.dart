import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/test_database.dart';

/// Issue #5325. A source logged before v419 can hold a bottom time as its
/// duration, and `duration` is not a rewritten column, so a revert that
/// puts the source back has to repair it as the rung did.
void main() {
  late AppDatabase db;
  late ChangeLogRevertService service;
  final repository = ChangeLogRepository();
  final entry = DateTime.utc(2024, 5, 25, 13, 15, 33);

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

  Future<DiveDataSourcesData> source() => (db.select(
    db.diveDataSources,
  )..where((t) => t.id.equals('source'))).getSingle();

  setUp(() async {
    db = await setUpTestDatabase();
    SyncClock.instance.configure(nodeId: 'node-test', now: () => 5000);
    service = ChangeLogRevertService(afterDiveWrites: (_) {});
    await insertDiver(db, 'me');
    await insertDive(db, 'dive', diverId: 'me');
    await db.customStatement(
      "UPDATE dives SET runtime = 3675 WHERE id = 'dive'",
    );
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'source',
            diveId: 'dive',
            isPrimary: const Value(false),
            mergeSourceSlot: const Value(0),
            // Dive #43 of #5308: the bottom time, logged before v419.
            duration: const Value(1485),
            entryTime: Value(entry),
            exitTime: Value(entry.add(const Duration(seconds: 3675))),
            importedAt: DateTime.utc(2026, 5, 27),
            createdAt: DateTime.utc(2026, 5, 27),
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

  test('a restored dive gets its source\'s recorded span back, not the '
      'logged bottom time', () async {
    await DiveRepository().deleteDive('dive');

    final result = await service.execute(
      await service.planOperation(await newestOperation()),
    );

    expect(result.reverted, greaterThan(0));
    final row = await source();
    expect(row.duration, 3675);
    // The lone-download check reads the repaired duration and finds a
    // single download, so the dive can be re-parsed.
    expect(row.isPrimary, isTrue);
    expect(row.mergeSourceSlot, isNull);
  });
}
