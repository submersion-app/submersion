import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/certifications/domain/entities/currency_scope.dart';

/// v458 (issue #5735): VDST has its own vdst_refresher, so the seeded
/// more_agencies_refresher row of an existing database loses 'vdst', as a
/// fresh install never had it. Without this, a VDST card saved with a CMAS
/// star matches both refreshers on an upgraded database. The specialty
/// currency rules gain VDST's own rebreather, cavern and decompression
/// courses, as a fresh install seeds them.
void main() {
  Future<void> setAgencies(AppDatabase db, String ruleId, String json) =>
      db.customStatement(
        'UPDATE certification_currency_rules SET applicable_agencies = ? '
        'WHERE id = ?',
        [json, ruleId],
      );

  /// A full database whose more_agencies_refresher row still lists 'vdst',
  /// as every database seeded before v458 does, whose specialty rules lack
  /// VDST's courses, plus a diver's own rule
  /// that names VDST. Closed, at [userVersion], ready to reopen.
  Future<File> databaseAt(int userVersion) async {
    final dir = Directory.systemTemp.createTempSync('v458_vdst_currency_rules');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'submersion.db'));

    final db = AppDatabase(
      NativeDatabase(file, setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);
    await setAgencies(db, 'more_agencies_refresher', '["idea","vdst","pdic"]');
    await db.customStatement(
      'UPDATE certification_currency_rules SET applicable_levels = ? '
      "WHERE id = 'rebreather_currency'",
      ['["rebreather"]'],
    );
    await db.customStatement(
      'INSERT INTO certification_currency_rules '
      '(id, name, clock_kind, applicable_agencies, applicable_levels, '
      'lapse_days, lead_days, is_built_in, created_at, updated_at) VALUES '
      "('custom-vdst', 'Club rule', 'activity', '[\"vdst\"]', '[]', "
      '365, 185, 0, 0, 0)',
    );
    await db.customStatement('PRAGMA user_version = $userVersion');
    await db.close();
    return file;
  }

  AppDatabase reopen(File file) {
    final db = AppDatabase(
      NativeDatabase(file, setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);
    return db;
  }

  Future<List<String>> agenciesOf(AppDatabase db, String ruleId) async {
    final row = await db
        .customSelect(
          'SELECT applicable_agencies FROM certification_currency_rules '
          'WHERE id = ?',
          variables: [Variable<String>(ruleId)],
        )
        .getSingle();
    return CurrencyScopeCodec.decodeStrings(
      row.read<String>('applicable_agencies'),
    );
  }

  /// The built-in refreshers a credential of [agency] at [level] matches.
  Future<Set<String>> builtInRefreshersFor(
    AppDatabase db,
    String agency,
    String level,
  ) async {
    final rows = await db
        .customSelect(
          'SELECT id, applicable_agencies, applicable_levels '
          'FROM certification_currency_rules '
          "WHERE is_built_in = 1 AND clock_kind = 'activity'",
        )
        .get();
    return {
      for (final r in rows)
        if (CurrencyScopeCodec.decodeStrings(
              r.read<String>('applicable_agencies'),
            ).contains(agency) &&
            CurrencyScopeCodec.decodeStrings(
              r.read<String>('applicable_levels'),
            ).contains(level))
          r.read<String>('id'),
    };
  }

  Future<List<String>> levelsOf(AppDatabase db, String ruleId) async {
    final row = await db
        .customSelect(
          'SELECT applicable_levels FROM certification_currency_rules '
          'WHERE id = ?',
          variables: [Variable<String>(ruleId)],
        )
        .getSingle();
    return CurrencyScopeCodec.decodeStrings(
      row.read<String>('applicable_levels'),
    );
  }

  test('v458 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(458));
    expect(AppDatabase.migrationVersions, contains(458));
    expect(
      AppDatabase.migrationStepCount(457),
      AppDatabase.migrationStepCount(458) + 1,
    );
  });

  test('removes vdst from more_agencies_refresher, and only vdst', () async {
    final db = reopen(await databaseAt(457));

    expect(await agenciesOf(db, 'more_agencies_refresher'), ['idea', 'pdic']);
  });

  test(
    'a VDST card saved with a CMAS star matches only vdst_refresher',
    () async {
      final db = reopen(await databaseAt(457));

      expect(await builtInRefreshersFor(db, 'vdst', 'cmas1StarDiver'), {
        'vdst_refresher',
      });
    },
  );

  test("leaves a diver's own rule alone", () async {
    final db = reopen(await databaseAt(457));

    expect(await agenciesOf(db, 'custom-vdst'), ['vdst']);
  });

  test('rebreather_currency gains the VDST rebreather courses', () async {
    final db = reopen(await databaseAt(457));

    expect(await levelsOf(db, 'rebreather_currency'), [
      'rebreather',
      'vdstScrRec',
      'vdstCcrBasic',
      'vdstCcrRec',
      'vdstCcrNormoxicTrimix',
      'vdstCcrAdvancedTrimix',
    ]);
  });

  test(
    'a VDST card saved with a generic tech level keeps a refresher',
    () async {
      final db = reopen(await databaseAt(457));

      expect(await builtInRefreshersFor(db, 'vdst', 'trimix'), {
        'vdst_refresher',
      });
    },
  );

  test('a database already at v458 is not touched', () async {
    final db = reopen(await databaseAt(458));

    expect(await agenciesOf(db, 'more_agencies_refresher'), [
      'idea',
      'vdst',
      'pdic',
    ]);
  });

  test('a fresh database has no vdst in more_agencies_refresher', () async {
    final db = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);

    expect(
      await agenciesOf(db, 'more_agencies_refresher'),
      isNot(contains('vdst')),
    );
    expect(await builtInRefreshersFor(db, 'vdst', 'cmas1StarDiver'), {
      'vdst_refresher',
    });
  });
}
