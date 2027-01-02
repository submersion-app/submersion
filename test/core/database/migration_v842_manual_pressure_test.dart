import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

// Use raw inserts so SQLite, rather than a repository or companion, supplies
// the defaults and enforces the constraints on both installation paths.
Future<void> verifyPressureStorage(AppDatabase db) async {
  Future<void> insert(
    String id, {
    String? diveId,
    double? pressure = 187.5,
  }) => db.customStatement(
    'INSERT INTO manual_pressure_observations '
    '(id, diver_id, dive_id, pressure_bar, observed_at, created_at, updated_at) '
    "VALUES (?, 'a', ?, ?, 123, 124, 125)",
    [id, diveId, pressure],
  );

  final observations = db.select(db.manualPressureObservations);
  await insert('quick');
  final quick = await observations.getSingle();
  expect(quick.pressureBar, 187.5);
  expect(quick.observedAt, 123);
  expect(quick.context, isEmpty);
  expect(quick.assignmentConfirmed, isFalse);
  expect(quick.diveId, isNull);
  expect(quick.tankId, isNull);
  expect(quick.boundary, isNull);
  expect(quick.gasO2, isNull);
  expect(quick.gasHe, isNull);

  Matcher constraint(String kind) => throwsA(
    isA<SqliteException>().having((e) => e.message, 'message', contains(kind)),
  );
  await expectLater(insert('quick'), constraint('UNIQUE'));
  await expectLater(insert('missing', pressure: null), constraint('NOT NULL'));
  await expectLater(insert('orphan', diveId: 'd'), constraint('FOREIGN KEY'));

  await db.customStatement(
    'INSERT INTO dives (id, diver_id, dive_date_time, created_at, updated_at) '
    "VALUES ('d', 'a', 100, 100, 100)",
  );
  await insert('linked', diveId: 'd', pressure: 90);
  final linked = db.select(db.manualPressureObservations)
    ..where((row) => row.id.equals('linked'));
  expect((await linked.getSingle()).diveId, 'd');
  await db.customStatement("DELETE FROM dives WHERE id = 'd'");
  final retained = await linked.getSingle();
  expect(retained.diveId, isNull);
  expect(retained.pressureBar, 90);
  await db.customStatement("DELETE FROM divers WHERE id = 'a'");
  expect(await observations.get(), isEmpty);
}

void main() {
  test(
    'new database preserves pressure facts until the diver is deleted',
    () async {
      final db = AppDatabase(
        NativeDatabase.memory(setup: registerAppSqlFunctions),
      );
      addTearDown(db.close);
      await db.customStatement(
        "INSERT INTO divers (id,name,created_at,updated_at) VALUES ('a','Diver',1,1)",
      );
      await verifyPressureStorage(db);
    },
  );

  test(
    'upgrade from v840 installs pressure storage and preserves populated data',
    () async {
      final dir = Directory.systemTemp.createTempSync('pressure842');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/db.sqlite');
      AppDatabase open() =>
          AppDatabase(NativeDatabase(file, setup: registerAppSqlFunctions));
      final old = open();
      await old.customStatement(
        "INSERT INTO divers (id,name,created_at,updated_at) VALUES ('a','Diver',1,1)",
      );
      await old.customStatement(
        'INSERT INTO dive_computers '
        '(id, diver_id, name, is_backup, created_at, updated_at) '
        "VALUES ('computer', 'a', 'Backup computer', 1, 1, 1)",
      );
      await dropChangeLogTriggers(old);
      await old.customStatement('DROP TABLE manual_pressure_observations');
      await old.customStatement('PRAGMA user_version=840');
      await old.close();
      final db = open();
      expect((await db.select(db.divers).getSingle()).name, 'Diver');
      expect(
        (await db
                .customSelect(
                  "SELECT name, is_backup FROM dive_computers WHERE id = 'computer'",
                )
                .getSingle())
            .read<String>('name'),
        'Backup computer',
      );
      expect(
        (await db
                .customSelect(
                  "SELECT is_backup FROM dive_computers WHERE id = 'computer'",
                )
                .getSingle())
            .read<bool>('is_backup'),
        isTrue,
      );
      expect(await db.select(db.manualPressureObservations).get(), isEmpty);
      expect(
        (await db
                .customSelect(
                  "PRAGMA index_list('manual_pressure_observations')",
                )
                .get())
            .map((r) => r.read<String>('name')),
        contains('idx_manual_pressure_observations_diver_time'),
      );
      await db.customStatement(
        'INSERT INTO manual_pressure_observations '
        '(id, diver_id, pressure_bar, observed_at, created_at, updated_at) '
        "VALUES ('upgrade-pressure', 'a', 200, 200, 201, 202)",
      );
      final pressure = await db
          .select(db.manualPressureObservations)
          .getSingle();
      expect(pressure.id, 'upgrade-pressure');
      expect(pressure.pressureBar, 200);
      expect(pressure.diverId, 'a');
      await db.close();

      final raw = sqlite3.open(file.path);
      addTearDown(raw.close);
      expect(raw.select('PRAGMA user_version').single['user_version'], 842);
      expect(
        raw
            .select(
              "SELECT name FROM sqlite_master WHERE type='table' AND name='manual_pressure_observations'",
            )
            .single['name'],
        'manual_pressure_observations',
      );
    },
  );

  test(
    'before-open repairs pressure storage missing from a current-version file',
    () async {
      final dir = Directory.systemTemp.createTempSync('pressure842-backstop');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/db.sqlite');
      AppDatabase open() =>
          AppDatabase(NativeDatabase(file, setup: registerAppSqlFunctions));
      final old = open();
      await old.customStatement(
        "INSERT INTO divers (id,name,created_at,updated_at) VALUES ('a','Diver',1,1)",
      );
      await old.customStatement('DROP TABLE manual_pressure_observations');
      await old.customStatement('PRAGMA user_version=842');
      await old.close();

      final repaired = open();
      addTearDown(repaired.close);
      expect(
        await repaired.select(repaired.manualPressureObservations).get(),
        isEmpty,
      );
      expect(
        (await repaired
                .customSelect(
                  "PRAGMA index_list('manual_pressure_observations')",
                )
                .get())
            .map((r) => r.read<String>('name')),
        contains('idx_manual_pressure_observations_diver_time'),
      );
    },
  );
}
