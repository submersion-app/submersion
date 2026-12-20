import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v457: connected_accounts.provider_account_id, the provider's own
/// id for the account a row signed in to (a Dropbox `account_id`).
/// Additive and nullable, so the sync floor holds.
void main() {
  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          final extra = withColumn ? ', provider_account_id TEXT' : '';
          rawDb.execute(
            'CREATE TABLE connected_accounts ('
            'id TEXT NOT NULL PRIMARY KEY, kind TEXT NOT NULL, '
            'label TEXT NOT NULL, account_identifier TEXT, '
            'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
            'hlc TEXT, location TEXT, nickname TEXT$extra)',
          );
          rawDb.execute(
            withColumn
                ? 'INSERT INTO connected_accounts (id, kind, label, '
                      'account_identifier, created_at, updated_at, '
                      "provider_account_id) VALUES ('a1', 'dropbox', "
                      "'Dropbox', 'diver@example.com', 1, 1, 'dbid:personal')"
                : 'INSERT INTO connected_accounts (id, kind, label, '
                      'account_identifier, created_at, updated_at) VALUES '
                      "('a1', 'dropbox', 'Dropbox', 'diver@example.com', 1, 1)",
          );
        },
      );

  Future<Map<String, Object?>> row(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT account_identifier, provider_account_id '
                "FROM connected_accounts WHERE id = 'a1'",
              )
              .getSingle())
          .data;

  test('v457 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(457));
    expect(AppDatabase.migrationVersions, contains(457));
  });

  test('this rung is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(457));
  });

  test(
    'upgrading from v456 adds the column, empty, and keeps the row',
    () async {
      final db = AppDatabase(dbAt(456));
      addTearDown(db.close);
      expect(await row(db), {
        'account_identifier': 'diver@example.com',
        'provider_account_id': null,
      });
    },
  );

  for (final version in [456, 457]) {
    test(
      'a database at v$version already carrying the column keeps its id',
      () async {
        final db = AppDatabase(dbAt(version, withColumn: true));
        addTearDown(db.close);
        expect(await row(db), {
          'account_identifier': 'diver@example.com',
          'provider_account_id': 'dbid:personal',
        });
      },
    );
  }

  test(
    'beforeOpen re-adds the column to a current database missing it',
    () async {
      final db = AppDatabase(dbAt(AppDatabase.currentSchemaVersion));
      addTearDown(db.close);
      expect(await row(db), {
        'account_identifier': 'diver@example.com',
        'provider_account_id': null,
      });
    },
  );
}
