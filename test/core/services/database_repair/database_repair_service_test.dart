import 'dart:io';

import 'package:drift/drift.dart' show ApplyInterceptor;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as raw;

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/open_check/open_check_store.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_repair/database_repair_service.dart';
import 'package:submersion/core/services/database_repair/repair_debt.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/change_log/data/services/change_log_settler.dart';

import '../../../helpers/statement_counter.dart';
import 'repair_example_rows.dart';

/// Settings > Data > Data tools > Repair database (issue #6053).
void main() {
  late Directory dir;
  late File file;
  late StatementCounter statements;
  late AppDatabase db;
  late int backups;

  Future<AppDatabase> open() async {
    statements = StatementCounter();
    final opened = AppDatabase(
      NativeDatabase(
        file,
        setup: (raw) {
          registerAppSqlFunctions(raw);
          raw.execute('PRAGMA busy_timeout = 100');
        },
      ).interceptWith(statements),
    );
    await opened.customSelect('SELECT 1').get();
    DatabaseService.instance.setTestDatabase(opened);
    return opened;
  }

  DatabaseRepairService service({Future<void> Function()? backup}) =>
      DatabaseRepairService(
        db: db,
        sync: SyncRepository(),
        backup: backup ?? () async => backups++,
      );

  Future<Object?> value(String sql) async =>
      (await db.customSelect(sql).getSingle()).data.values.single;

  Map<RepairStep, RepairStepState> states(RepairReport report) => {
    for (final MapEntry(:key, :value) in report.steps.entries) key: value.state,
  };
  Map<RepairStep, int> corrected(RepairReport report) => {
    for (final MapEntry(:key, :value) in report.steps.entries)
      key: value.corrected,
  };

  Future<void> insertComputer(String id) => db.customStatement(
    'INSERT INTO dive_computers (id, name, model, created_at, updated_at) '
    "VALUES ('$id', '$id', '$id', 1, 1)",
  );

  Future<void> clearChangeLog() async {
    await ChangeLogSettler(db).settle();
    await db.customStatement('DELETE FROM change_log_fields');
    await db.customStatement('DELETE FROM change_log_events');
    await db.customStatement('DELETE FROM change_log_operations');
  }

  setUp(() async {
    backups = 0;
    dir = Directory.systemTemp.createTempSync('database_repair');
    file = File(p.join(dir.path, 'library.db'));
    db = await open();
  });
  tearDown(() async {
    DatabaseService.instance.resetForTesting();
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('a healthy database has nothing to repair', () async {
    final seen = <RepairReport>[];
    final report = await service().run(onProgress: seen.add);

    expect(states(report).values.toSet(), {RepairStepState.done});
    expect(report.foundNothing, isTrue);
    expect(backups, 1);
    // Each step is announced as it starts, in order, with the later waiting.
    expect([
      for (final step in RepairStep.values)
        seen.any(
          (r) =>
              r.steps[step]!.state == RepairStepState.running &&
              RepairStep.values
                  .skip(step.index + 1)
                  .every((s) => r.steps[s]!.state == RepairStepState.waiting),
        ),
    ], everyElement(isTrue));
  });

  test('it waits for a download that is half way through its dives', () async {
    final download = await RepairDebt.begin(db);
    await insertWrongDiveDetails(db);
    var latest = RepairReport.waiting();

    final running = service().run(onProgress: (r) => latest = r);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    // Shown as running, since the diver cannot leave the page meanwhile, but
    // a backup made now would miss the dives still to come.
    expect(states(latest)[RepairStep.backup], RepairStepState.running);
    expect(backups, 0);
    expect(states(latest)[RepairStep.structure], RepairStepState.waiting);
    expect(await value(combinedOtu), 10);

    // It leaves its own rows to the repair, which is the last debt open.
    await download.settle();
    final report = await running;
    expect(backups, 1);
    expect(states(report).values.toSet(), {RepairStepState.done});
    expect(corrected(report)[RepairStep.diveDetails], greaterThan(0));
    expect((await OpenCheckStore.read(db)).repairsOwed, isFalse);
  });

  test('dives that arrive during the backup are backed up too', () async {
    final divesInBackups = <Object?>[];
    final report = await service(
      backup: () async {
        divesInBackups.add(await value('SELECT count(*) FROM dives'));
        if (divesInBackups.length > 1) return;
        final download = await RepairDebt.begin(db);
        await insertWrongDiveDetails(db);
        await download.settle();
      },
    ).run();

    expect(divesInBackups, [0, 3]);
    expect(states(report).values.toSet(), {RepairStepState.done});
    expect(await value(combinedOtu), 30);
    expect((await OpenCheckStore.read(db)).repairsOwed, isFalse);
  });

  test('a failed backup leaves repairs that were owed as they were', () async {
    await OpenCheckStore.setRepairsOwed(db, true);
    await service(
      backup: () async => throw const FileSystemException('disk full'),
    ).run();
    expect((await OpenCheckStore.read(db)).repairsOwed, isTrue);
  });

  test('damage stops it before the backup', () async {
    final root =
        await value(
              "SELECT rootpage FROM sqlite_master WHERE name = 'dive_weights'",
            )
            as int;
    final size = await value('PRAGMA page_size') as int;
    DatabaseService.instance.resetForTesting();
    await db.close();
    final bytes = file.readAsBytesSync();
    bytes.fillRange((root - 1) * size, root * size, 0xFF);
    file.writeAsBytesSync(bytes);
    db = await open();

    final report = await service().run();

    expect(states(report), {
      RepairStep.file: RepairStepState.failed,
      RepairStep.backup: RepairStepState.skipped,
      RepairStep.structure: RepairStepState.skipped,
      RepairStep.diveDetails: RepairStepState.skipped,
      RepairStep.computers: RepairStepState.skipped,
    });
    expect(backups, 0);
    expect(report.foundNothing, isFalse);
  });

  test('without a backup nothing is changed', () async {
    await insertWrongDiveDetails(db);

    final report = await service(
      backup: () async => throw const FileSystemException('disk full'),
    ).run();

    expect(states(report), {
      RepairStep.file: RepairStepState.done,
      RepairStep.backup: RepairStepState.failed,
      RepairStep.structure: RepairStepState.skipped,
      RepairStep.diveDetails: RepairStepState.skipped,
      RepairStep.computers: RepairStepState.skipped,
    });
    expect(await value(combinedOtu), 10);
    expect((await OpenCheckStore.read(db)).repairsOwed, isFalse);
  });

  test('each kind of problem is repaired and counted once', () async {
    await insertWrongDiveDetails(db);
    await insertComputer('Teric');
    await db.customStatement('DROP INDEX idx_dives_diver_datetime');

    final report = await service().run();

    expect(states(report).values.toSet(), {RepairStepState.done});
    expect(corrected(report), {
      RepairStep.file: 0,
      RepairStep.backup: 0,
      RepairStep.structure: 1,
      RepairStep.diveDetails: 4,
      RepairStep.computers: 1,
    });
    expect(report.foundNothing, isFalse);
    expect(await value(combinedOtu), 30);
    expect(await value('PRAGMA foreign_keys'), 1);
    expect(await OpenCheckStore.read(db), (
      stamp: openStampFor(db),
      repairsOwed: false,
    ));

    expect((await service().run()).foundNothing, isTrue);
  });

  test('old readings kept on purpose are not a repair that failed', () async {
    // Their cylinder is gone, so no series can take them, and the pass keeps
    // the table for as long as it holds the only copy.
    for (final sql in [
      'INSERT INTO dives (id, dive_date_time, created_at, updated_at) '
          "VALUES ('old', 1, 1, 1)",
      'CREATE TABLE tank_pressure_profiles (id TEXT NOT NULL PRIMARY KEY, '
          'dive_id TEXT NOT NULL, tank_id TEXT NOT NULL, '
          'timestamp INTEGER NOT NULL, pressure REAL NOT NULL)',
      "INSERT INTO tank_pressure_profiles VALUES ('p', 'old', 'gone', 0, 200)",
    ]) {
      await db.customStatement(sql);
    }

    final report = await service().run();

    expect(states(report).values.toSet(), {RepairStepState.done});
    expect(corrected(report)[RepairStep.structure], 0);
    expect(await value('SELECT count(*) FROM tank_pressure_profiles'), 1);
  });

  test('a structure no repair can put right is said to be so', () async {
    await db.customStatement('DROP INDEX idx_dives_diver_datetime');
    // Nothing brings back a column of the offline map list.
    await db.customStatement(
      'ALTER TABLE cached_regions RENAME COLUMN name TO other',
    );

    final report = await service().run();

    expect(states(report)[RepairStep.structure], RepairStepState.failed);
    expect(corrected(report)[RepairStep.structure], 1);
    expect(states(report)[RepairStep.computers], RepairStepState.done);
    expect((await OpenCheckStore.read(db)).repairsOwed, isTrue);
  });

  test('what only the second pass could put right is counted too', () async {
    await insertProfileWithoutHistory(db);

    final report = await service().run(
      onProgress: (report) {
        // Another writer gets in the way of the first pass alone.
        final structure = report.steps[RepairStep.structure]!.state;
        statements.failOn = structure == RepairStepState.running
            ? 'INTO dive_profile_series_history'
            : null;
      },
    );

    expect(states(report)[RepairStep.structure], RepairStepState.failed);
    expect(corrected(report)[RepairStep.diveDetails], 1);
    expect(await value('SELECT count(*) FROM dive_profile_series_history'), 1);
  });

  test('a repair the database cannot remember is still a repair', () async {
    await insertWrongDiveDetails(db);
    await OpenCheckStore.clearStamp(db);
    statements.failOn = 'INSERT INTO open_check (id, stamp';

    final report = await service().run();

    expect(states(report).values.toSet(), {RepairStepState.done});
    expect(await value(combinedOtu), 30);
    expect((await OpenCheckStore.read(db)).stamp, isNull);
  });

  test('a step that fails does not stop the later ones', () async {
    await insertWrongDiveDetails(db);
    await insertComputer('Teric');
    statements.failOn = 'UPDATE dive_data_sources SET duration';

    final report = await service().run();

    expect(states(report), {
      RepairStep.file: RepairStepState.done,
      RepairStep.backup: RepairStepState.done,
      RepairStep.structure: RepairStepState.done,
      RepairStep.diveDetails: RepairStepState.failed,
      RepairStep.computers: RepairStepState.done,
    });
    expect(corrected(report)[RepairStep.diveDetails], 3);
    expect(report.foundNothing, isFalse);
    expect(await value('PRAGMA foreign_keys'), 1);
  });

  test('a repair cut short is finished by the next open', () async {
    statements.failOn = 't.shared_computer_ids IS NULL';
    final report = await service().run();
    expect(report.steps[RepairStep.computers]!.state, RepairStepState.failed);
    expect((await OpenCheckStore.read(db)).repairsOwed, isTrue);
    await db.close();

    db = await open();
    expect(db.ranFullPass, isTrue);
    expect((await OpenCheckStore.read(db)).repairsOwed, isFalse);
  });

  test(
    'another connection holding the file fails only the step it meets',
    () async {
      await insertWrongDiveDetails(db);
      final other = raw.sqlite3.open(file.path);
      addTearDown(other.close);

      final report = await service().run(
        onProgress: (report) {
          final running = report.steps.values
              .where((s) => s.state == RepairStepState.running)
              .map((s) => s.step)
              .firstOrNull;
          if (running == RepairStep.structure) other.execute('BEGIN IMMEDIATE');
          if (running == RepairStep.diveDetails) other.execute('ROLLBACK');
        },
      );

      expect(states(report), {
        RepairStep.file: RepairStepState.done,
        RepairStep.backup: RepairStepState.done,
        RepairStep.structure: RepairStepState.failed,
        RepairStep.diveDetails: RepairStepState.done,
        RepairStep.computers: RepairStepState.done,
      });
      expect(await value(combinedOtu), 30);
      expect(await value('PRAGMA foreign_keys'), 1);
    },
  );

  test('the corrections are one change log entry that can be undone', () async {
    await insertWrongDiveDetails(db);
    await clearChangeLog();

    await service().run();
    await ChangeLogSettler(db).settle();

    final operation = (await db.select(db.changeLogOperations).get()).single;
    expect(operation.source, ChangeLogSource.system.name);
    expect(operation.label, ChangeLogLabels.databaseRepair);
    expect(operation.eventCount, greaterThan(0));

    final revert = ChangeLogRevertService(afterDiveWrites: (_) {});
    await revert.execute(await revert.planOperation(operation.id));
    expect(await value(combinedOtu), 10);
    expect(await value(startOfMovedDive), kStartOfMovedDive);
    expect(await value(durationOfSource), 1500);
    expect(await value(lastServiceDate), 1000);
  });

  test(
    'a repair of nothing but a start time can be undone, and the undo too',
    () async {
      await insertDiveWithWrongStart(db);
      await clearChangeLog();

      final report = await service().run();
      expect(corrected(report)[RepairStep.diveDetails], 1);
      expect(await value(startOfMovedDive), kEntryOfMovedDive);

      final revert = ChangeLogRevertService(afterDiveWrites: (_) {});
      Future<void> undo(String operationId) async =>
          revert.execute(await revert.planOperation(operationId));

      await ChangeLogSettler(db).settle();
      final repair = (await db.select(db.changeLogOperations).get()).single;
      var latest = repair.id;
      // Undoing the repair, the undo, and the undo of that.
      for (final start in [
        kStartOfMovedDive,
        kEntryOfMovedDive,
        kStartOfMovedDive,
      ]) {
        await undo(latest);
        expect(await value(startOfMovedDive), start);
        await ChangeLogSettler(db).settle();
        latest =
            await value(
                  "SELECT id FROM change_log_operations WHERE revert_of_id = "
                  "'$latest'",
                )
                as String;
      }
    },
  );

  test('a profile the repair demotes comes back with the undo', () async {
    await insertComputer('Teric');
    await insertComputer('Perdix');
    await insertDuplicateProfile(db, own: 'Teric', other: 'Perdix');
    await clearChangeLog();

    await service().run();
    expect(await value(duplicateIsShown), 0);

    await ChangeLogSettler(db).settle();
    final repair = (await db.select(db.changeLogOperations).get()).single;
    final revert = ChangeLogRevertService(afterDiveWrites: (_) {});
    await revert.execute(await revert.planOperation(repair.id));
    expect(await value(duplicateIsShown), 1);
  });

  test('a missing profile history row counts as a correction', () async {
    await insertProfileWithoutHistory(db);

    final report = await service().run();

    expect(await value('SELECT count(*) FROM dive_profile_series_history'), 1);
    expect(corrected(report)[RepairStep.diveDetails], 1);
    expect(report.foundNothing, isFalse);
    expect((await service().run()).foundNothing, isTrue);
  });

  test('a repair that corrects nothing leaves no entry to show', () async {
    await service().run();
    await ChangeLogSettler(db).settle();

    final shown = await db
        .customSelect(
          'SELECT 1 FROM change_log_operations '
          'WHERE event_count > 0 OR summary_count IS NOT NULL',
        )
        .get();
    expect(shown, isEmpty);
  });

  test('what the diver chose stays', () async {
    // The site's own values, saved on the dive to hold if the site changes.
    await db.customStatement(
      'INSERT INTO dive_sites (id, name, altitude, water_type, created_at, '
      "updated_at) VALUES ('lake', 'Lake', 1500, 'fresh', 1, 1)",
    );
    await db.customStatement(
      'INSERT INTO dives (id, dive_date_time, site_id, altitude, water_type, '
      "created_at, updated_at) VALUES ('own', 1, 'lake', 1500, 'fresh', 1, 1)",
    );
    await insertLabelNamedTank(db);
    await insertComputer('Teric');
    await service().run(); // gives the computer its gear item
    for (final sql in [
      // Its item was taken off this dive, so nothing links the two.
      'INSERT INTO dives (id, diver_id, dive_date_time, computer_id, '
          "created_at, updated_at) VALUES ('off', 'me', 1, 'Teric', 1, 1)",
      'INSERT INTO dives (id, dive_date_time, hand_set_fields, created_at, '
          "updated_at) VALUES ('cleared', 1, '[\"waterTemp\"]', 1, 1)",
      'INSERT INTO dive_data_sources (id, dive_id, is_primary, water_temp, '
          "imported_at, created_at) VALUES ('s', 'cleared', 1, 21.5, 1, 1)",
    ]) {
      await db.customStatement(sql);
    }

    await service().run();

    expect(await value(nameOfLabelledTank), 'Left');
    expect(await value("SELECT altitude FROM dives WHERE id = 'own'"), 1500);
    expect(
      await value("SELECT water_type FROM dives WHERE id = 'own'"),
      'fresh',
    );
    expect(
      await value("SELECT count(*) FROM dive_equipment WHERE dive_id = 'off'"),
      0,
    );
    expect(
      await value("SELECT water_temp FROM dives WHERE id = 'cleared'"),
      isNull,
    );
  });
}
