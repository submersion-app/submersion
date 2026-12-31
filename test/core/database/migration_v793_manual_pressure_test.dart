import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

void main() {
  test(
    'upgrade from v790 installs pressure storage and indexed diver timeline',
    () async {
      final dir = Directory.systemTemp.createTempSync('pressure793');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/db.sqlite');
      AppDatabase open() =>
          AppDatabase(NativeDatabase(file, setup: registerAppSqlFunctions));
      final old = open();
      await old.customStatement(
        "INSERT INTO divers (id,name,created_at,updated_at) VALUES ('a','Diver',1,1)",
      );
      await dropChangeLogTriggers(old);
      await old.customStatement('DROP TABLE manual_pressure_observations');
      await old.customStatement('PRAGMA user_version=790');
      await old.close();
      final db = open();
      addTearDown(db.close);
      expect((await db.select(db.divers).getSingle()).name, 'Diver');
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
    },
  );
}
