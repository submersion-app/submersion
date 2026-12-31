import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

void main() {
  test('v794 advances the schema for the shared planner defaults', () {
    expect(AppDatabase.migrationVersions, contains(794));
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(794));
  });

  test('v790 plans retain their original switch depth on upgrade', () async {
    final dir = Directory.systemTemp.createTempSync('v794_switch');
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
}
