import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

void main() {
  test('v792 adds one migration after v791 without raising the v780 floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(792));
    expect(AppDatabase.migrationVersions.where((v) => v == 792), hasLength(1));
    expect(AppDatabase.minimumCompatibleSchemaVersion, 780);
  });

  for (final from in [700, 780, 781, 782, 790, 791, 792]) {
    test(
      'opening v$from restores measurement storage and reports each upgrade step',
      () async {
        final progress = <(int, int)>[];
        final db = AppDatabase(
          NativeDatabase.memory(
            setup: (raw) {
              raw.execute('PRAGMA user_version = $from');
              raw.execute('CREATE TABLE dives (id TEXT NOT NULL PRIMARY KEY)');
              raw.execute(
                'CREATE TABLE species (id TEXT NOT NULL PRIMARY KEY, '
                'common_name TEXT NOT NULL, scientific_name TEXT, '
                'category TEXT NOT NULL, taxonomy_class TEXT, description TEXT, '
                'photo_path TEXT, is_built_in INTEGER NOT NULL DEFAULT 0, '
                'hlc TEXT, is_group INTEGER NOT NULL DEFAULT 0)',
              );
            },
          ),
          onMigrationProgress: (step, total) => progress.add((step, total)),
        );
        addTearDown(db.close);

        expect(await db.select(db.diverHealthMeasurements).get(), isEmpty);
        final steps = AppDatabase.migrationStepCount(from);
        expect(progress, [for (var i = 1; i <= steps; i++) (i, steps)]);
      },
    );
  }
}
