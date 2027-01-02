import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

void main() {
  test('v834 advances the schema for the bailout reserve columns', () {
    expect(AppDatabase.migrationVersions, contains(834));
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(834));
  });

  test('v830 settings and plans retain their ordinary reserve on upgrade', () async {
    final dir = Directory.systemTemp.createTempSync('v834_bailout');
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
        "INSERT INTO diver_settings (id,diver_id,planner_reserve_pressure,created_at,updated_at) VALUES ('s','d',70,1,3)",
      );
      await old.customStatement(
        "INSERT INTO dive_plans (id,diver_id,name,reserve_pressure,created_at,updated_at) VALUES ('p','d','Reef',65,1,4)",
      );
      await dropChangeLogTriggers(old);
      for (final column in [
        'bailout_residual_pressure',
        'bailout_demand_margin_percent',
      ]) {
        await old.customStatement('ALTER TABLE dive_plans DROP COLUMN $column');
        await old.customStatement(
          'ALTER TABLE diver_settings DROP COLUMN planner_$column',
        );
      }
      await old.customStatement('PRAGMA user_version = 830');
    } finally {
      await old.close();
    }
    final db = open();
    addTearDown(db.close);
    final settings = await db.select(db.diverSettings).getSingle();
    expect(settings.plannerReservePressure, 70);
    expect(settings.plannerBailoutResidualPressure, 50);
    expect(settings.plannerBailoutDemandMarginPercent, isNull);
    expect(settings.updatedAt, 3);
    final plan = await db.select(db.divePlans).getSingle();
    expect(plan.reservePressure, 65);
    expect(plan.bailoutResidualPressure, isNull);
    expect(plan.bailoutDemandMarginPercent, isNull);
    expect(plan.updatedAt, 4);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), AppDatabase.currentSchemaVersion);
  });
}
