import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v458: diver_settings gains dive_detail_order_customised, whether the
/// diver arranged the Dive Details cards themselves (issue #5940). Not null,
/// default false, no backfill: a diver from before the column is judged by
/// whether the saved order is one of the shipped defaults, so nothing needs
/// writing here. Numbered 458: main holds 457; open #5737 claims 454 and
/// #5738 455.
void main() {
  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          final extra = withColumn
              ? ', dive_detail_order_customised INTEGER NOT NULL DEFAULT 0'
              : '';
          rawDb.execute(
            'CREATE TABLE diver_settings (id TEXT NOT NULL PRIMARY KEY, '
            'diver_id TEXT NOT NULL$extra)',
          );
          rawDb.execute(
            withColumn
                ? 'INSERT INTO diver_settings '
                      '(id, diver_id, dive_detail_order_customised) '
                      "VALUES ('s1', 'd1', 1)"
                : "INSERT INTO diver_settings (id, diver_id) "
                      "VALUES ('s1', 'd1')",
          );
        },
      );

  Future<bool?> customised(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT dive_detail_order_customised FROM diver_settings',
              )
              .getSingle())
          .read<bool?>('dive_detail_order_customised');

  test('v458 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(458));
    expect(AppDatabase.migrationVersions, contains(458));
    expect(
      AppDatabase.migrationStepCount(457),
      AppDatabase.migrationStepCount(458) + 1,
    );
  });

  test('the column is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(458));
  });

  test('upgrade from 457 adds the column reading false', () async {
    final db = AppDatabase(dbAt(457));
    addTearDown(db.close);
    expect(await customised(db), isFalse);
  });

  test('beforeOpen heals a database already at v458 that lacks it', () async {
    final db = AppDatabase(dbAt(458));
    addTearDown(db.close);
    expect(await customised(db), isFalse);
  });

  for (final version in [457, 458]) {
    test('the assert is idempotent at v$version', () async {
      final db = AppDatabase(dbAt(version, withColumn: true));
      addTearDown(db.close);
      expect(await customised(db), isTrue);
    });
  }
}
