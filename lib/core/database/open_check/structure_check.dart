import 'package:drift/drift.dart';

import 'package:submersion/core/database/change_log/change_log_trigger_sql.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/open_check/expected_structure.dart';

/// One column as SQLite reports it. [primaryKey] is its 1-based place in the
/// primary key, 0 when it is not part of it.
typedef ColumnShape = ({String type, bool notNull, int primaryKey});

/// The tables, columns, indexes and triggers of a database, reduced to what
/// the open-time routines can put right. The change log's triggers are left
/// out: `_assertChangeLog` compares its own at every open.
class DatabaseStructure {
  const DatabaseStructure({
    required this.tables,
    required this.indexes,
    required this.triggers,
  });

  final Map<String, Map<String, ColumnShape>> tables;
  final Set<String> indexes;
  final Set<String> triggers;
}

enum StructureProblem {
  missingTable,
  missingColumn,
  changedColumn,
  missingIndex,
  missingTrigger,

  /// Something the open-time routines remove (see [kLeftoverStructure]).
  leftover,
}

class StructureDifference {
  const StructureDifference(this.problem, this.name);

  final StructureProblem problem;

  /// A table, index or trigger name, or `table.column`.
  final String name;

  @override
  String toString() => '${problem.name} $name';
}

/// Reads the structure [db] holds right now, in two statements.
Future<DatabaseStructure> readStructure(DatabaseConnectionUser db) async {
  // A virtual table's shadow tables would read as tables of their own; the
  // comparison ignores names it does not expect, so they need no filter.
  final columns = await db
      .customSelect(
        'SELECT m.name AS table_name, c.name AS name, c.type AS type, '
        'c."notnull" AS not_null, c.pk AS pk '
        'FROM sqlite_master m JOIN pragma_table_info(m.name) c '
        "WHERE m.type = 'table' AND substr(m.name, 1, 7) <> 'sqlite_'",
      )
      .get();
  final tables = <String, Map<String, ColumnShape>>{};
  for (final row in columns) {
    (tables[row.read<String>('table_name')] ??= {})[row.read<String>(
      'name',
    )] = (
      type: _storedType(row.read<String>('type')),
      notNull: row.read<int>('not_null') != 0,
      primaryKey: row.read<int>('pk'),
    );
  }
  tables.updateAll((_, columns) => _withRowIdNotNull(columns));

  final others = await db
      .customSelect(
        'SELECT type, name FROM sqlite_master '
        "WHERE type IN ('index', 'trigger') "
        "AND substr(name, 1, 7) <> 'sqlite_'",
      )
      .get();
  final indexes = <String>{};
  final triggers = <String>{};
  for (final row in others) {
    final name = row.read<String>('name');
    if (row.read<String>('type') == 'index') {
      indexes.add(name);
    } else if (!name.startsWith(kChangeLogTriggerPrefix)) {
      triggers.add(name);
    }
  }
  return DatabaseStructure(
    tables: tables,
    indexes: indexes,
    triggers: triggers,
  );
}

/// The declared type as Drift spells it. One rung added its flag as BOOLEAN,
/// which stores the same 0 and 1.
String _storedType(String declared) => switch (declared.toUpperCase()) {
  'BOOLEAN' => 'INTEGER',
  final type => type,
};

/// [columns] with a row id marked as never null. An `INTEGER PRIMARY KEY` is
/// one whether or not its CREATE says NOT NULL: drift says it, and some
/// hand-written rungs did not.
Map<String, ColumnShape> _withRowIdNotNull(Map<String, ColumnShape> columns) {
  final keys = [
    for (final MapEntry(:key, :value) in columns.entries)
      if (value.primaryKey > 0) (key, value),
  ];
  if (keys case [(final name, final shape)] when shape.type == 'INTEGER') {
    return {
      ...columns,
      name: (type: shape.type, notNull: true, primaryKey: shape.primaryKey),
    };
  }
  return columns;
}

/// What [live] lacks, holds differently or should no longer hold. Anything
/// else it has beyond [expected] is ignored: a newer build may have added it,
/// and no routine would remove it.
List<StructureDifference> compareStructure(
  DatabaseStructure expected,
  DatabaseStructure live,
) {
  final found = <StructureDifference>[];
  void add(StructureProblem problem, String name) =>
      found.add(StructureDifference(problem, name));

  for (final MapEntry(key: table, value: columns) in expected.tables.entries) {
    final liveColumns = live.tables[table];
    if (liveColumns == null) {
      add(StructureProblem.missingTable, table);
      continue;
    }
    for (final MapEntry(key: column, value: shape) in columns.entries) {
      final liveShape = liveColumns[column];
      if (liveShape == null) {
        add(StructureProblem.missingColumn, '$table.$column');
      } else if (liveShape != shape) {
        add(StructureProblem.changedColumn, '$table.$column');
      }
    }
  }
  for (final name in expected.indexes.difference(live.indexes)) {
    add(StructureProblem.missingIndex, name);
  }
  for (final name in expected.triggers.difference(live.triggers)) {
    add(StructureProblem.missingTrigger, name);
  }
  for (final name in kLeftoverStructure) {
    final dot = name.indexOf('.');
    final present = dot < 0
        ? live.tables.containsKey(name)
        : live.tables[name.substring(0, dot)]?.containsKey(
                name.substring(dot + 1),
              ) ??
              false;
    if (present) add(StructureProblem.leftover, name);
  }
  return found;
}

/// How [db] differs from what this build expects; empty when it does not.
Future<List<StructureDifference>> findStructureDifferences(
  AppDatabase db,
) async => compareStructure(expectedStructure(db), await readStructure(db));
