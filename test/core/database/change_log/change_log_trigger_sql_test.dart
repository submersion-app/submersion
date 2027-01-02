import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/change_log/change_log_policy.dart';
import 'package:submersion/core/database/change_log/change_log_trigger_sql.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_record_overlay.dart';

import '../../../helpers/test_database.dart';
import 'change_log_support.dart';

ChangeLogTableSpec _specFor(AppDatabase db, String table) =>
    changeLogSpecsFor(db).singleWhere((s) => s.table == table);

List<String> _allTriggers(AppDatabase db) => [
  for (final spec in changeLogSpecsFor(db))
    ...buildChangeLogTriggers(
      spec,
      changeLogTables[spec.table]!,
      schemaVersion: 1,
    ),
];

void main() {
  late AppDatabase db;

  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  test('a single key is its own column', () {
    expect(changeLogRecordIdSql('OLD', ['id']), 'OLD."id"');
  });

  test('a composite key joins with a pipe, matching syncRecordId', () async {
    final keys = _specFor(db, 'dive_equipment').keyColumns;
    expect(keys, ['dive_id', 'equipment_id']);

    final row = await db
        .customSelect(
          'SELECT ${changeLogRecordIdSql('o', keys)} AS id '
          "FROM (SELECT 'd1' AS dive_id, 'e1' AS equipment_id) AS o",
        )
        .getSingle();

    expect(
      row.read<String>('id'),
      syncRecordId('diveEquipment', {'diveId': 'd1', 'equipmentId': 'e1'}),
    );
  });

  test('a natural key record uses that key', () {
    expect(_specFor(db, 'settings').keyColumns, ['key']);
    expect(_specFor(db, 'dive_safety_reviews').keyColumns, ['dive_id']);
  });

  test('no credential column appears in any generated trigger', () {
    final sql = _allTriggers(db).join('\n');
    for (final column in changeLogCredentialColumns) {
      expect(sql, isNot(contains('"$column"')), reason: column);
    }
    expect(sql, isNot(contains('"shared_library_memberships"')));
  });

  test('a delete copy keeps ignored columns but never a clock', () {
    final delete = buildChangeLogTriggers(
      _specFor(db, 'dives'),
      ChangeLogClass.tracked,
      schemaVersion: 1,
    ).singleWhere((s) => s.contains('AFTER DELETE'));

    expect(delete, contains('OLD."created_at"'));
    expect(delete, isNot(contains('OLD."hlc"')));
  });

  test('a tracked table gets all three triggers', () {
    final statements = buildChangeLogTriggers(
      _specFor(db, 'dives'),
      ChangeLogClass.tracked,
      schemaVersion: 1,
    );
    expect(statements, hasLength(3));
    expect(
      statements.every(
        (s) => s.contains('CREATE TRIGGER "$kChangeLogTriggerPrefix'),
      ),
      isTrue,
    );
  });

  test('a series table gets a delete and an opt-in update and insert '
      'trigger', () {
    final statements = buildChangeLogTriggers(
      _specFor(db, 'dive_profile_series'),
      ChangeLogClass.deleteCopyOnly,
      schemaVersion: 1,
    );
    expect(statements, hasLength(3));
    expect(statements.where((s) => s.contains('AFTER DELETE')), hasLength(1));
    const optIn =
        "o.label IN ('database_repair', 'merge', "
        "'remove_duplicate_cylinders', 'remove_source', "
        "'reparse', 'resync', 'set_primary_source', 'split_dive', "
        "'undo_merge', "
        "'update_planned_dives')";
    final update = statements.singleWhere((s) => s.contains('AFTER UPDATE'));
    expect(update, contains(optIn));
    // A re-parse replaces a series, so its revert must see the new one to
    // take it away (issue #4848).
    final insert = statements.singleWhere((s) => s.contains('AFTER INSERT'));
    expect(insert, contains(optIn));
  });

  test('a delete copy only table outside the opt-in gets only a delete '
      'trigger', () {
    final statements = buildChangeLogTriggers(
      _specFor(db, 'dive_safety_reviews'),
      ChangeLogClass.deleteCopyOnly,
      schemaVersion: 1,
    );
    expect(statements, hasLength(1));
    expect(statements.single, contains('AFTER DELETE'));
  });

  // A combine moves a folded dive's tide record in place, and its revert
  // must move it back: only that column, only inside an opted-in operation.
  test('a tide record gets a delete and an opt-in update of its dive '
      'only', () {
    final statements = buildChangeLogTriggers(
      _specFor(db, 'tide_records'),
      ChangeLogClass.deleteCopyOnly,
      schemaVersion: 1,
    );
    expect(statements, hasLength(2));
    final update = statements.singleWhere((s) => s.contains('AFTER UPDATE'));
    expect(update, contains("'split_dive'"));
    expect(update, contains("('dive_id', OLD.\"dive_id\", NEW.\"dive_id\")"));
    expect(update, isNot(contains("'tide_state'")));
  });

  test('a finding and a series lineage row log no insert', () {
    for (final table in [
      'dive_safety_findings',
      'dive_profile_series_history',
    ]) {
      final spec = table == 'dive_profile_series_history'
          ? changeLogRawTableSpecs.firstWhere((s) => s.table == table)
          : _specFor(db, table);
      final statements = buildChangeLogTriggers(
        spec,
        changeLogTables[table]!,
        schemaVersion: 1,
      );
      expect(
        statements.where((s) => s.contains('AFTER INSERT')),
        isEmpty,
        reason: table,
      );
    }
  });

  test('an excluded table gets none', () {
    expect(
      buildChangeLogTriggers(
        _specFor(db, 'sync_records'),
        ChangeLogClass.excluded,
        schemaVersion: 1,
      ),
      isEmpty,
    );
  });

  test('an update only compares tracked columns', () {
    final update = buildChangeLogTriggers(
      _specFor(db, 'dives'),
      ChangeLogClass.tracked,
      schemaVersion: 1,
    ).singleWhere((s) => s.contains('AFTER UPDATE'));

    expect(update, contains('OLD."notes" IS NOT NEW."notes"'));
    expect(update, isNot(contains('OLD."updated_at" IS NOT')));
    expect(update, isNot(contains('OLD."hlc"')));
  });

  test('generated triggers are stable across runs', () {
    final first = _allTriggers(db);
    final second = _allTriggers(db);
    expect(first, second);
    expect(changeLogTriggersHash(first), changeLogTriggersHash(second));
    expect(
      changeLogTriggersHash(first),
      isNot(changeLogTriggersHash(first.skip(1).toList())),
    );
  });

  String updateTriggerOf(String table) => buildChangeLogTriggers(
    _specFor(db, table),
    changeLogTables[table]!,
    schemaVersion: 1,
  ).singleWhere((s) => s.contains('AFTER UPDATE'));

  test('a finding gets an opt-in update trigger that compares only '
      'dismissed_at', () {
    final update = updateTriggerOf('dive_safety_findings');
    expect(update, contains('OLD."dismissed_at" IS NOT NEW."dismissed_at"'));
    expect(update, isNot(contains('"severity"')));
    expect(update, isNot(contains('"value"')));
    expect(update, isNot(contains('"engine_version"')));
  });

  test('a condition finding gets the same opt-in update trigger', () {
    final update = updateTriggerOf('equipment_findings');
    expect(update, contains('OLD."dismissed_at" IS NOT NEW."dismissed_at"'));
    expect(update, isNot(contains('"severity"')));
    expect(update, isNot(contains('"value"')));
    expect(update, isNot(contains('"engine_version"')));
    expect(update, contains("substr(o.label, 1, 12) = 'record_edit:'"));
  });

  test('the opt-in clause matches a sitting by its label prefix', () {
    expect(
      updateTriggerOf('dive_profile_series'),
      contains("substr(o.label, 1, 12) = 'record_edit:'"),
    );
  });

  test('a declared column the file lacks is left out', () {
    final spec = _specFor(db, 'dives');
    final narrowed = spec.narrowedTo({'id', 'notes'});
    expect(narrowed.columns, ['id', 'notes']);
    expect(narrowed.keyColumns, ['id']);
  });

  group('nesting stays flat however wide the table', () {
    // SQLite compiles a trigger with one recursion per UNION ALL arm and
    // per term of a flat OR chain; the 241-column diver_settings delete
    // trigger overflowed the browser's sqlite3.wasm stack and broke the
    // engine (test/web/database/web_database_change_log_triggers_test.dart
    // runs the real thing there).
    test('no trigger copies columns with a UNION ALL', () {
      for (final statement in _allTriggers(db)) {
        expect(statement, isNot(contains('UNION ALL')));
      }
    });

    test('no trigger chains more than a few ORs at one level', () {
      for (final statement in _allTriggers(db)) {
        expect(
          _mostOrsAtOneLevel(statement),
          lessThanOrEqualTo(2),
          reason: statement.substring(0, 80),
        );
      }
    });

    test('a balanced OR nests by halves', () {
      expect(changeLogBalancedOr(['a']), 'a');
      expect(changeLogBalancedOr(['a', 'b']), '(a OR b)');
      expect(changeLogBalancedOr(['a', 'b', 'c']), '(a OR (b OR c))');
      final wide = changeLogBalancedOr([for (var i = 0; i < 256; i++) 't$i']);
      expect(_deepestParenthesis(wide), 8);
      expect(' OR '.allMatches(wide), hasLength(255));
    });

    test('a balanced OR refuses an empty list', () {
      expect(() => changeLogBalancedOr([]), throwsArgumentError);
    });
  });

  group('the widest table logs through the flat shape', () {
    setUp(() async {
      await insertDiver(db, 'diver');
      await db
          .into(db.diverSettings)
          .insert(
            DiverSettingsCompanion.insert(
              id: 'settings',
              diverId: 'diver',
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      await clearLog(db);
    });

    test('an edit logs only its fields, under its own event', () async {
      await db.customStatement(
        "UPDATE diver_settings SET depth_unit = 'feet', "
        "temperature_unit = 'fahrenheit' WHERE id = 'settings'",
      );

      final events = await logEvents(db);
      expect(events, hasLength(1));
      expect(events.single['action'], 'U');
      final fields = await logFields(db, events.single['id']! as int);
      expect(fields.keys, unorderedEquals(['depth_unit', 'temperature_unit']));
      expect(fields['depth_unit']!.$2, 'feet');
      expect(fields['temperature_unit']!.$2, 'fahrenheit');
    });

    test('a delete copies every non-null column under its event', () async {
      final row = await db
          .customSelect("SELECT * FROM diver_settings WHERE id = 'settings'")
          .getSingle();

      await db.customStatement(
        "DELETE FROM diver_settings WHERE id = 'settings'",
      );

      final events = await logEvents(db);
      expect(events, hasLength(1));
      expect(events.single['action'], 'D');
      final fields = await logFields(db, events.single['id']! as int);
      expect(fields['id'], ('settings', null));
      expect(fields['diver_id'], ('diver', null));
      final copied = {
        for (final MapEntry(:key, :value) in row.data.entries)
          if (value != null && !changeLogDeleteCopySkips(key)) key,
      };
      expect(copied.length, greaterThan(100), reason: 'a wide row');
      expect(fields.keys, unorderedEquals(copied));
      for (final MapEntry(:key, :value) in fields.entries) {
        expect(value.$1, row.data[key], reason: key);
      }
      final strays = await db
          .customSelect(
            'SELECT COUNT(*) AS n FROM change_log_fields WHERE event_id '
            'NOT IN (SELECT id FROM change_log_events)',
          )
          .getSingle();
      expect(strays.read<int>('n'), 0);
    });
  });
}

/// The most ` OR `s joined directly at any one parenthesis level, outside
/// quoted strings.
int _mostOrsAtOneLevel(String sql) {
  final counts = [0];
  var most = 0;
  var quoted = false;
  for (var i = 0; i < sql.length; i++) {
    final char = sql[i];
    if (char == "'") quoted = !quoted;
    if (quoted) continue;
    if (char == '(') counts.add(0);
    if (char == ')') counts.removeLast();
    if (sql.startsWith(' OR ', i)) {
      counts.last++;
      if (counts.last > most) most = counts.last;
    }
  }
  return most;
}

int _deepestParenthesis(String sql) {
  var depth = 0;
  var deepest = 0;
  for (final char in sql.split('')) {
    if (char == '(') depth++;
    if (char == ')') depth--;
    if (depth > deepest) deepest = depth;
  }
  return deepest;
}
