import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/change_log/change_log_trigger_sql.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/open_check/structure_check.dart';

import '../../../helpers/test_database.dart';

const _text = (type: 'TEXT', notNull: false, primaryKey: 0);
const _id = (type: 'TEXT', notNull: true, primaryKey: 1);

DatabaseStructure _structure({
  Map<String, Map<String, ColumnShape>> tables = const {
    'dives': {'id': _id, 'notes': _text},
    'trips': {'id': _id},
  },
  Set<String> indexes = const {'idx_a'},
  Set<String> triggers = const {'trg_a'},
}) => DatabaseStructure(tables: tables, indexes: indexes, triggers: triggers);

void main() {
  void expectOnly(
    DatabaseStructure live,
    StructureProblem problem,
    String name,
  ) {
    final found = compareStructure(_structure(), live);
    expect(found, hasLength(1));
    expect(found.single.problem, problem);
    expect(found.single.name, name);
  }

  test('identical structures have no differences', () {
    expect(compareStructure(_structure(), _structure()), isEmpty);
  });

  test('a missing table is one difference, not one per column', () {
    expectOnly(
      _structure(
        tables: const {
          'trips': {'id': _id},
        },
      ),
      StructureProblem.missingTable,
      'dives',
    );
  });

  test('a missing column', () {
    expectOnly(
      _structure(
        tables: const {
          'dives': {'id': _id},
          'trips': {'id': _id},
        },
      ),
      StructureProblem.missingColumn,
      'dives.notes',
    );
  });

  for (final (what, shape) in const [
    ('type', (type: 'REAL', notNull: false, primaryKey: 0)),
    ('NOT NULL', (type: 'TEXT', notNull: true, primaryKey: 0)),
    ('primary key', (type: 'TEXT', notNull: false, primaryKey: 2)),
  ]) {
    test('a changed $what', () {
      expectOnly(
        _structure(
          tables: {
            'dives': {'id': _id, 'notes': shape},
            'trips': const {'id': _id},
          },
        ),
        StructureProblem.changedColumn,
        'dives.notes',
      );
    });
  }

  test('a row id reads the same with and without NOT NULL', () async {
    // Drift writes the NOT NULL, a hand-written rung may not have. SQLite
    // never stores a null in an INTEGER PRIMARY KEY either way.
    final db = createTestDatabase();
    addTearDown(db.close);
    await db.customStatement('CREATE TABLE a (id INTEGER PRIMARY KEY)');
    await db.customStatement(
      'CREATE TABLE b (id INTEGER NOT NULL PRIMARY KEY)',
    );
    // A text key does take a null, so there the difference is real.
    await db.customStatement('CREATE TABLE c (id TEXT PRIMARY KEY)');
    final live = await readStructure(db);
    expect(live.tables['a'], live.tables['b']);
    expect(live.tables['c']!['id']!.notNull, isFalse);
  });

  test('BOOLEAN reads as the INTEGER drift declares', () async {
    // dive_plans.o2_narcotic was added by hand as BOOLEAN. Both store 0 and
    // 1, and drift reads both.
    final db = createTestDatabase();
    addTearDown(db.close);
    await db.customStatement('CREATE TABLE a (id TEXT, flag BOOLEAN)');
    final live = await readStructure(db);
    expect(live.tables['a']!['flag']!.type, 'INTEGER');
  });

  test('a missing index', () {
    expectOnly(
      _structure(indexes: const {}),
      StructureProblem.missingIndex,
      'idx_a',
    );
  });

  test('a missing trigger', () {
    expectOnly(
      _structure(triggers: const {}),
      StructureProblem.missingTrigger,
      'trg_a',
    );
  });

  test('a leftover table', () {
    expectOnly(
      _structure(
        tables: const {
          'dives': {'id': _id, 'notes': _text},
          'trips': {'id': _id},
          'backup_info': {'id': _id},
        },
      ),
      StructureProblem.leftover,
      'backup_info',
    );
  });

  test('a leftover column', () {
    final expected = _structure(
      tables: const {
        'diver_settings': {'id': _id},
      },
    );
    final found = compareStructure(
      expected,
      _structure(
        tables: const {
          'diver_settings': {'id': _id, 'default_ceiling_source': _text},
        },
      ),
    );
    expect(found.single.problem, StructureProblem.leftover);
    expect(found.single.name, 'diver_settings.default_ceiling_source');
  });

  test('an unknown extra table, column, index and trigger are ignored', () {
    final live = _structure(
      tables: const {
        'dives': {'id': _id, 'notes': _text, 'from_the_future': _text},
        'trips': {'id': _id},
        'new_table': {'id': _id},
      },
      indexes: const {'idx_a', 'idx_new'},
      triggers: const {'trg_a', 'trg_new'},
    );
    expect(compareStructure(_structure(), live), isEmpty);
  });

  test('the change log triggers are not part of the structure', () async {
    final db = createTestDatabase();
    addTearDown(db.close);
    final stored = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'trigger' "
          "AND name LIKE '$kChangeLogTriggerPrefix%'",
        )
        .get();
    expect(stored, isNotEmpty);
    final live = await readStructure(db);
    expect(
      live.triggers.where((n) => n.startsWith(kChangeLogTriggerPrefix)),
      isEmpty,
    );
  });

  for (final column in const [
    'dives.weather_code',
    'dive_tanks.transmitter_serial',
    'diver_settings.trend_gap_collapse_months',
    'buddies.name_suffix',
    'dive_sites.notes',
  ]) {
    test('$column dropped from a real database is found', () async {
      final db = createTestDatabase();
      addTearDown(db.close);
      // SQLite will not drop a column a trigger names.
      await dropChangeLogTriggers(db);
      final [table, name] = column.split('.');
      await db.customStatement('ALTER TABLE $table DROP COLUMN $name');

      final found = await findStructureDifferences(db);
      expect(found.map((d) => '${d.problem.name} ${d.name}'), [
        'missingColumn $column',
      ]);
    });
  }
}
