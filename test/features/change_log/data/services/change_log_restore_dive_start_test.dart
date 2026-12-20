import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/test_database.dart';

/// Issue #5702. A dive logged before v443 can hold a filled plan's planned
/// start beside the computer's entry time, which the rung rewrote on every
/// live dive and every peer's sync apply rewrites too. A revert that puts
/// such a dive back has to repair it the same way, or this device would
/// list it at the guess while every other one lists it at the entry.
void main() {
  late AppDatabase db;
  late ChangeLogRevertService service;
  final repository = ChangeLogRepository();
  final planned = DateTime.utc(2026, 12, 13, 9, 1).millisecondsSinceEpoch;
  final dived = DateTime.utc(2026, 12, 13, 8, 38).millisecondsSinceEpoch;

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

  Future<int> startOf(String id) async => (await (db.select(
    db.dives,
  )..where((t) => t.id.equals(id))).getSingle()).diveDateTime;

  setUp(() async {
    db = await setUpTestDatabase();
    SyncClock.instance.configure(nodeId: 'node-test', now: () => 5000);
    service = ChangeLogRevertService(afterDiveWrites: (_) {});
    await insertDiver(db, 'me');
    await insertDive(db, 'dive', diverId: 'me');
    // The shape a fill left before v443: the planned guess as the start.
    await db.customStatement(
      'UPDATE dives SET dive_date_time = ?, entry_time = ? '
      "WHERE id = 'dive'",
      [planned, dived],
    );
    await repository.settleAll();
    await clearLog(db);
    await db.customStatement('DELETE FROM change_log_operations');
  });

  tearDown(() async {
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  test('a dive put back starts at its entry time', () async {
    await DiveRepository().deleteDive('dive');

    final result = await service.execute(
      await service.planOperation(await newestOperation()),
    );

    expect(result.reverted, greaterThan(0));
    expect(await startOf('dive'), dived);
  });

  test('a plan put back keeps its own start', () async {
    await db.customStatement(
      "UPDATE dives SET is_planned = 1 WHERE id = 'dive'",
    );
    await repository.settleAll();
    await clearLog(db);
    await db.customStatement('DELETE FROM change_log_operations');
    await DiveRepository().deleteDive('dive');

    await service.execute(await service.planOperation(await newestOperation()));

    expect(await startOf('dive'), planned);
  });
}
