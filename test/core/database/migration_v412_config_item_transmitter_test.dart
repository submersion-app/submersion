import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v412: cylinder_config_items gain a nullable
/// transmitter_equipment_id column (issue #5323), the Transmitter gear item
/// on a saved cylinder. Null means no transmitter, so no saved cylinder is
/// rewritten, and the sync floor does not move.
void main() {
  NativeDatabase dbAt(int version) => NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = $version');
      rawDb.execute(
        'CREATE TABLE cylinder_config_items (id TEXT NOT NULL PRIMARY KEY, '
        'config_id TEXT NOT NULL, sort_order INTEGER NOT NULL DEFAULT 0, '
        'label TEXT, tank_role TEXT NOT NULL, '
        'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)',
      );
      rawDb.execute(
        'INSERT INTO cylinder_config_items '
        '(id, config_id, label, tank_role, created_at, updated_at) '
        "VALUES ('i1', 'c1', 'Left', 'sidemountLeft', 1, 1)",
      );
    },
  );

  test('v412 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(412));
    expect(AppDatabase.migrationVersions, contains(412));
    expect(
      AppDatabase.migrationStepCount(411),
      AppDatabase.migrationStepCount(412) + 1,
    );
  });

  test('the column does not raise the sync floor past 411', () {
    // v412 itself does not move the floor; later rungs (v433) may raise it.
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(412));
  });

  test(
    'upgrading from v411 keeps every cylinder, with no transmitter',
    () async {
      final db = AppDatabase(dbAt(411));
      addTearDown(db.close);
      final rows = await db
          .customSelect(
            'SELECT label, transmitter_equipment_id FROM cylinder_config_items',
          )
          .get();
      expect(rows.single.read<String?>('transmitter_equipment_id'), isNull);
      expect(rows.single.read<String>('label'), 'Left');
    },
  );

  test('beforeOpen heals a database already at v412 that lacks it', () async {
    final db = AppDatabase(dbAt(412));
    addTearDown(db.close);
    final columns =
        (await db
                .customSelect("PRAGMA table_info('cylinder_config_items')")
                .get())
            .map((c) => c.read<String>('name'))
            .toSet();
    expect(columns, contains('transmitter_equipment_id'));
  });
}
