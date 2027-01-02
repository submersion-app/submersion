import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite3;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

void main() {
  test('v845 advances the schema for the shared planner defaults', () {
    expect(AppDatabase.migrationVersions, contains(845));
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(845));
  });

  test('v790 plans retain their original switch depth on upgrade', () async {
    final dir = Directory.systemTemp.createTempSync('v833_switch');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'plans.db'));
    AppDatabase open() =>
        AppDatabase(NativeDatabase(file, setup: registerAppSqlFunctions));
    final old = open();
    try {
      await old.customStatement(
        "INSERT INTO divers (id,name,created_at,updated_at) VALUES ('d','Diver',1,2)",
      );
      await old.customStatement(
        "INSERT INTO dive_plans (id,diver_id,name,setpoint_switch_depth,created_at,updated_at) VALUES ('p','d','Reef',12,1,4)",
      );
      await dropChangeLogTriggers(old);
      for (final column in ['portable_engine_json']) {
        await old.customStatement('ALTER TABLE dive_plans DROP COLUMN $column');
      }
      await old.customStatement(
        'ALTER TABLE dive_plan_series DROP COLUMN starting_exposure_omitted',
      );
      await old.customStatement('PRAGMA user_version = 790');
    } finally {
      await old.close();
    }
    final db = open();
    addTearDown(db.close);
    expect(await db.select(db.divePlanSeries).get(), isEmpty);
    final plan = await db.select(db.divePlans).getSingle();
    expect(plan.setpointSwitchDepth, 12);

    expect(plan.portableEngineJson, isNull);
    expect(plan.updatedAt, 4);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), AppDatabase.currentSchemaVersion);
  });

  test(
    'populated v840 databases upgrade to v845 and reopen independently',
    () async {
      final dir = Directory.systemTemp.createTempSync('v845_populated');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File(p.join(dir.path, 'plans.db'));
      AppDatabase open() =>
          AppDatabase(NativeDatabase(file, setup: registerAppSqlFunctions));

      final seed = open();
      await seed.customStatement(
        "INSERT INTO divers (id,name,created_at,updated_at) VALUES ('d','Diver',1,2)",
      );
      await seed.customStatement(
        "INSERT INTO dive_plans (id,diver_id,name,setpoint_switch_depth,created_at,updated_at) VALUES ('p','d','Reef',12,1,4)",
      );
      await dropChangeLogTriggers(seed);
      await seed.customStatement(
        'ALTER TABLE dive_plans DROP COLUMN portable_engine_json',
      );
      await seed.customStatement(
        'ALTER TABLE dive_plan_series DROP COLUMN starting_exposure_omitted',
      );
      await seed.customStatement('PRAGMA user_version = 840');
      await seed.close();

      final upgraded = open();
      final plan = await upgraded.select(upgraded.divePlans).getSingle();
      expect(plan.id, 'p');
      expect(plan.name, 'Reef');
      expect(plan.setpointSwitchDepth, 12);
      expect(plan.portableEngineJson, isNull);
      await upgraded.close();

      final raw = sqlite3.sqlite3.open(file.path);
      addTearDown(raw.close);
      expect(raw.select('PRAGMA user_version').first['user_version'], 845);
      expect(raw.select('SELECT id, name FROM dive_plans').first, {
        'id': 'p',
        'name': 'Reef',
      });
    },
  );
}
