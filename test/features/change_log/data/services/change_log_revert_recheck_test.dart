import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/change_log/domain/entities/change_log_event.dart';
import 'package:submersion/features/change_log/domain/entities/change_log_revert_plan.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/test_database.dart';

/// A revert of only what did not change checks again when it writes: a sync
/// or an edit can land between the plan and the write.
void main() {
  late AppDatabase db;
  late ChangeLogRevertService service;
  final repository = ChangeLogRepository();

  setUp(() async {
    db = await setUpTestDatabase();
    SyncClock.instance.configure(nodeId: 'node-test', now: () => 5000);
    service = ChangeLogRevertService(afterDiveWrites: (_) {});
    await insertDiver(db, 'me');
    await insertDive(db, 'dive', diverId: 'me', notes: 'Calm');
    await repository.settleAll();
    await clearLog(db);
    await db.customStatement('DELETE FROM change_log_operations');
    await SyncRepository().clearPendingRecords();
  });

  tearDown(() async {
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  /// Runs [statements] as one entry and returns it.
  Future<String> entry(
    List<String> statements, {
    ChangeLogSource source = ChangeLogSource.manual,
  }) async {
    late final String id;
    await ChangeLogScope.run(
      db,
      source: source,
      body: () async {
        id = ChangeLogScope.currentOperationId!;
        for (final statement in statements) {
          await db.customStatement(statement);
        }
      },
    );
    return id;
  }

  Future<void> synced(String statement) =>
      entry([statement], source: ChangeLogSource.sync);

  Future<ChangeLogRevertPlan> planned(String operationId) async {
    await repository.settleAll();
    return service.planOperation(operationId);
  }

  Future<Map<String, Object?>?> row(String table, String id) async =>
      (await db
              .customSelect("SELECT * FROM $table WHERE id = '$id'")
              .getSingleOrNull())
          ?.data;

  Future<Object?> revertedBy(String operationId) async =>
      (await row('change_log_operations', operationId))!['reverted_by_id'];

  group('an edit', () {
    test('to a value changed after the plan is kept', () async {
      final plan = await planned(
        await entry(["UPDATE dives SET notes = 'Current' WHERE id = 'dive'"]),
      );
      expect(plan.hasChangedSince, isFalse);
      await synced("UPDATE dives SET notes = 'Newer' WHERE id = 'dive'");
      await SyncRepository().clearPendingRecords();

      final result = await service.execute(plan, includeChangedSince: false);

      expect((await row('dives', 'dive'))!['notes'], 'Newer');
      expect(result.reverted, 0);
      expect(result.kept, 1);
      expect(result.operationId, isNull);
      final kept = result.keptItems.single;
      expect(kept.changedSince, isTrue);
      expect(kept.current, 'Newer');
      expect(await SyncRepository().getPendingRecords(), isEmpty);
      expect(await revertedBy(plan.operationId), isNull);
    });

    test('to a value a running sync changes is kept', () async {
      final plan = await planned(
        await entry(["UPDATE dives SET notes = 'Current' WHERE id = 'dive'"]),
      );
      final merge = Completer<void>();
      final sync = SyncCoordinator.run(() async {
        await merge.future;
        await synced("UPDATE dives SET notes = 'Newer' WHERE id = 'dive'");
      });
      final revert = service.execute(plan, includeChangedSince: false);
      merge.complete();
      await sync;

      expect((await revert).kept, 1);
      expect((await row('dives', 'dive'))!['notes'], 'Newer');
    });

    test('goes back beside one that is kept', () async {
      final plan = await planned(
        await entry([
          "UPDATE dives SET notes = 'Current', rating = 3 WHERE id = 'dive'",
        ]),
      );
      expect(plan.items, hasLength(2));
      await synced("UPDATE dives SET notes = 'Newer' WHERE id = 'dive'");

      final result = await service.execute(plan, includeChangedSince: false);

      final dive = (await row('dives', 'dive'))!;
      expect(dive['notes'], 'Newer');
      expect(dive['rating'], isNull);
      expect(result.reverted, 1);
      expect(result.kept, 1);
      expect(
        await revertedBy(plan.operationId),
        isNull,
        reason: 'what was kept is still there to undo',
      );
    });

    test('someone else took back leaves nothing to do', () async {
      final plan = await planned(
        await entry(["UPDATE dives SET notes = 'Current' WHERE id = 'dive'"]),
      );
      await synced("UPDATE dives SET notes = 'Calm' WHERE id = 'dive'");

      final result = await service.execute(plan, includeChangedSince: false);

      expect(result.reverted, 0);
      expect(result.kept, 0);
    });

    test('to a record deleted after the plan is kept', () async {
      final plan = await planned(
        await entry(["UPDATE dives SET notes = 'Current' WHERE id = 'dive'"]),
      );
      await synced("DELETE FROM dives WHERE id = 'dive'");
      await SyncRepository().clearPendingRecords();

      final result = await service.execute(plan, includeChangedSince: false);

      expect(result.reverted, 0);
      expect(result.keptItems.single.block, ChangeLogBlock.recordGone);
      expect(await SyncRepository().getPendingRecords(), isEmpty);
    });

    test('goes back over the newer value when the diver chose that', () async {
      final plan = await planned(
        await entry(["UPDATE dives SET notes = 'Current' WHERE id = 'dive'"]),
      );
      await synced("UPDATE dives SET notes = 'Newer' WHERE id = 'dive'");

      final result = await service.execute(plan);

      expect((await row('dives', 'dive'))!['notes'], 'Calm');
      expect(result.reverted, 1);
    });
  });

  group('a created record', () {
    late ChangeLogRevertPlan plan;

    setUp(() async {
      plan = await planned(
        await entry([
          'INSERT INTO dives (id, diver_id, dive_date_time, created_at, '
              "updated_at) VALUES ('new', 'me', 2000, 0, 0)",
        ]),
      );
      expect(plan.items.single.removesRecord, isTrue);
      expect(plan.hasChangedSince, isFalse);
    });

    test('goes when nothing changed', () async {
      final result = await service.execute(plan, includeChangedSince: false);

      expect(result.reverted, 1);
      expect(await row('dives', 'new'), isNull);
    });

    test('edited after the plan stays', () async {
      await synced("UPDATE dives SET notes = 'Mine' WHERE id = 'new'");

      final result = await service.execute(plan, includeChangedSince: false);

      expect((await row('dives', 'new'))?['notes'], 'Mine');
      expect(result.reverted, 0);
      expect(result.keptItems.single.changedSince, isTrue);
    });

    test('given a cylinder after the plan stays', () async {
      await synced(
        "INSERT INTO dive_tanks (id, dive_id) VALUES ('tank', 'new')",
      );

      final result = await service.execute(plan, includeChangedSince: false);

      expect(await row('dives', 'new'), isNotNull);
      expect(await row('dive_tanks', 'tank'), isNotNull);
      expect(result.kept, 1);
    });

    test('given a cylinder just after the log settled stays', () async {
      service = ChangeLogRevertService(
        repository: _SavesAfterSettle(
          () => synced(
            "INSERT INTO dive_tanks (id, dive_id) VALUES ('tank', 'new')",
          ),
        ),
        afterDiveWrites: (_) {},
      );

      final result = await service.execute(plan, includeChangedSince: false);

      expect(await row('dives', 'new'), isNotNull);
      expect(await row('dive_tanks', 'tank'), isNotNull);
      expect(result.reverted, 0);
      expect(result.kept, 1);
    });

    test('edited by a save that joined its entry stays', () async {
      // No scope and moments later, as a diver saving the dive again: the
      // settler files it under the entry that created the dive.
      await db.customStatement(
        "UPDATE dives SET notes = 'Mine' WHERE id = 'new'",
      );

      final result = await service.execute(plan, includeChangedSince: false);

      final joined = await repository.getEvents(plan.operationId);
      expect(joined.map((e) => e.action), contains(ChangeLogAction.update));
      expect((await row('dives', 'new'))?['notes'], 'Mine');
      expect(result.reverted, 0);
      expect(result.keptItems.single.changedSince, isTrue);
      expect(await revertedBy(plan.operationId), isNull);
    });

    test(
      'given a cylinder by such a save just after the settle stays',
      () async {
        service = ChangeLogRevertService(
          repository: _SavesAfterSettle(
            () => db.customStatement(
              "INSERT INTO dive_tanks (id, dive_id) VALUES ('tank', 'new')",
            ),
          ),
          afterDiveWrites: (_) {},
        );

        final result = await service.execute(plan, includeChangedSince: false);

        expect(await row('dives', 'new'), isNotNull);
        expect(await row('dive_tanks', 'tank'), isNotNull);
        expect(result.kept, 1);
      },
    );
  });

  test('a record its own entry edited after creating it goes', () async {
    final plan = await planned(
      await entry([
        'INSERT INTO dives (id, diver_id, dive_date_time, created_at, '
            "updated_at) VALUES ('new', 'me', 2000, 0, 0)",
        "INSERT INTO dive_tanks (id, dive_id) VALUES ('tank', 'new')",
        "UPDATE dives SET notes = 'Planned' WHERE id = 'new'",
      ]),
    );

    final result = await service.execute(plan, includeChangedSince: false);

    expect(result.kept, 0);
    expect(await row('dives', 'new'), isNull);
    expect(await revertedBy(plan.operationId), result.operationId);
  });

  test('a record edited and then deleted returns as it was before', () async {
    final plan = await planned(
      await entry([
        "UPDATE dives SET notes = 'Current' WHERE id = 'dive'",
        "DELETE FROM dives WHERE id = 'dive'",
      ]),
    );

    final result = await service.execute(plan, includeChangedSince: false);

    expect((await row('dives', 'dive'))?['notes'], 'Calm');
    expect(result.kept, 0);
    expect(await revertedBy(plan.operationId), result.operationId);
  });

  test('a deleted record that came back after the plan is kept', () async {
    final plan = await planned(
      await entry(["DELETE FROM dives WHERE id = 'dive'"]),
    );
    expect(plan.items.single.restoresRecord, isTrue);
    await synced(
      'INSERT INTO dives (id, diver_id, dive_date_time, created_at, '
      "updated_at, notes) VALUES ('dive', 'me', 1000, 0, 0, 'Newer')",
    );

    final result = await service.execute(plan, includeChangedSince: false);

    expect((await row('dives', 'dive'))!['notes'], 'Newer');
    expect(result.reverted, 0);
    expect(result.keptItems.single.block, ChangeLogBlock.alreadyRestored);
  });

  group('a deleted record deleted once more', () {
    const comeBack =
        'INSERT INTO dives (id, diver_id, dive_date_time, created_at, '
        "updated_at, notes) VALUES ('dive', 'me', 1000, 0, 0, 'Newer')";
    const delete = "DELETE FROM dives WHERE id = 'dive'";

    test('after the plan stays deleted', () async {
      final plan = await planned(await entry([delete]));
      // As a restore on another device and a deletion after it, pulled in
      // two syncs.
      await synced(comeBack);
      await synced(delete);

      final result = await service.execute(plan, includeChangedSince: false);

      expect(await row('dives', 'dive'), isNull);
      expect(result.reverted, 0);
      expect(result.keptItems.single.changedSince, isTrue);
      expect(await revertedBy(plan.operationId), isNull);
    });

    test('after the plan returns when the diver chose that', () async {
      final plan = await planned(await entry([delete]));
      await synced(comeBack);
      await synced(delete);

      final result = await service.execute(plan);

      expect((await row('dives', 'dive'))?['notes'], 'Calm');
      expect(result.reverted, 1);
    });

    test('before the plan returns', () async {
      // Undone and redone: what happened by the time of the plan is what
      // the plan was made from.
      final operationId = await entry([delete]);
      await synced(comeBack);
      await synced(delete);
      final plan = await planned(operationId);

      final result = await service.execute(plan, includeChangedSince: false);

      expect((await row('dives', 'dive'))?['notes'], 'Calm');
      expect(result.reverted, 1);
      expect(result.kept, 0);
    });

    test('keeps out what needs it', () async {
      await db.customStatement(
        "INSERT INTO dive_tanks (id, dive_id) VALUES ('tank', 'dive')",
      );
      await repository.settleAll();
      final plan = await planned(
        await entry(["DELETE FROM dive_tanks WHERE id = 'tank'", delete]),
      );
      expect(plan.items, hasLength(2));
      await synced(comeBack);
      await synced(delete);

      final result = await service.execute(plan, includeChangedSince: false);

      expect(await row('dives', 'dive'), isNull);
      expect(await row('dive_tanks', 'tank'), isNull);
      expect(result.reverted, 0);
      expect(result.kept, 2);
    });
  });
}

/// Runs a save each time the log has settled, as one that lands between that
/// and the revert's own transaction.
class _SavesAfterSettle extends ChangeLogRepository {
  _SavesAfterSettle(this._save);

  final Future<void> Function() _save;

  @override
  Future<void> settleAll({
    Duration budget = const Duration(milliseconds: 100),
  }) async {
    await super.settleAll(budget: budget);
    await _save();
  }
}
