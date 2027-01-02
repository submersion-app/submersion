import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite3;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

void main() {
  test('v843 advances the schema for the bottom switch columns', () {
    expect(AppDatabase.migrationVersions, contains(843));
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(843));
  });

  test('v790 plans retain their original switch depth on upgrade', () async {
    final dir = Directory.systemTemp.createTempSync('v835_switch');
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
      for (final column in [
        'setpoint_switch_at_bottom',
        'setpoint_switch_segment_id',
      ]) {
        await old.customStatement('ALTER TABLE dive_plans DROP COLUMN $column');
      }
      await old.customStatement('PRAGMA user_version = 790');
    } finally {
      await old.close();
    }
    final db = open();
    addTearDown(db.close);
    final plan = await db.select(db.divePlans).getSingle();
    expect(plan.setpointSwitchDepth, 12);
    expect(plan.setpointSwitchAtBottom, isFalse);
    expect(plan.setpointSwitchSegmentId, isNull);
    expect(plan.updatedAt, 4);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), AppDatabase.currentSchemaVersion);
  });

  test(
    'a populated v840 file upgrades to v843 and preserves its data',
    () async {
      final dir = Directory.systemTemp.createTempSync('v840_to_v843_switch');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File(p.join(dir.path, 'populated.db'));
      AppDatabase open() =>
          AppDatabase(NativeDatabase(file, setup: registerAppSqlFunctions));

      final seeded = open();
      await seeded.customStatement(
        "INSERT INTO divers (id,name,created_at,updated_at) "
        "VALUES ('d','Diver',1,2)",
      );
      await seeded.customStatement(
        "INSERT INTO dive_plans (id,diver_id,name,setpoint_switch_depth,"
        "setpoint_switch_at_bottom,setpoint_switch_segment_id,created_at,"
        "updated_at) VALUES ('p','d','Reef',12,0,NULL,1,4)",
      );
      await seeded.customStatement(
        "INSERT INTO dive_computers (id,name,is_backup,created_at,updated_at) "
        "VALUES ('c','Backup computer',1,1,4)",
      );
      await dropChangeLogTriggers(seeded);
      await seeded.customStatement(
        'ALTER TABLE dive_plans DROP COLUMN setpoint_switch_at_bottom',
      );
      await seeded.customStatement(
        'ALTER TABLE dive_plans DROP COLUMN setpoint_switch_segment_id',
      );
      await seeded.customStatement('PRAGMA user_version = 840');
      await seeded.close();

      final upgraded = open();
      final plan = await upgraded.select(upgraded.divePlans).getSingle();
      final computer = await upgraded
          .select(upgraded.diveComputers)
          .getSingle();
      expect(plan.name, 'Reef');
      expect(plan.setpointSwitchDepth, 12);
      expect(plan.setpointSwitchAtBottom, isFalse);
      expect(plan.setpointSwitchSegmentId, isNull);
      expect(computer.name, 'Backup computer');
      expect(computer.isBackup, isTrue);
      await upgraded.close();

      final independentlyReopened = sqlite3.sqlite3.open(file.path);
      addTearDown(independentlyReopened.close);
      final version = independentlyReopened.select('PRAGMA user_version');
      expect(version.single.values.single, AppDatabase.currentSchemaVersion);
    },
  );
}
