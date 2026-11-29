/// Generates the change log's capture triggers (issue #3922).
///
/// Pure string building, so it can be tested without a database. Every
/// statement fires inside someone's save, so nothing here may depend on data
/// that could be missing: see [ChangeLogTableSpec.narrowedTo].
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:submersion/core/database/change_log/change_log_policy.dart';

const kChangeLogTriggerPrefix = 'change_log_trg_';

/// Milliseconds since the epoch. `unixepoch('subsec')` is not on every
/// SQLCipher build we ship.
const _nowSql = "CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)";

/// A table as the triggers see it.
class ChangeLogTableSpec {
  const ChangeLogTableSpec({
    required this.table,
    required this.keyColumns,
    required this.columns,
  });

  final String table;
  final List<String> keyColumns;
  final List<String> columns;

  /// This spec without the columns [present] lacks. SQLite accepts
  /// `OLD."missing"` when a trigger is created and fails when it fires, so a
  /// column drift declares that an upgraded file lacks would otherwise fail
  /// the diver's save.
  ChangeLogTableSpec narrowedTo(Set<String> present) => ChangeLogTableSpec(
    table: table,
    keyColumns: keyColumns,
    columns: [
      for (final column in columns)
        if (present.contains(column)) column,
    ],
  );
}

/// Logged tables made by raw SQL, which `allTables` does not list. A profile's
/// revision lineage lives here, and a restored dive needs it back.
const List<ChangeLogTableSpec> changeLogRawTableSpecs = [
  ChangeLogTableSpec(
    table: 'dive_profile_series_history',
    keyColumns: ['series_id'],
    columns: [
      'series_id',
      'dive_id',
      'parent_series_id',
      'root_series_id',
      'content_hash',
      'revision_kind',
      'created_at',
    ],
  ),
];

List<ChangeLogTableSpec> changeLogSpecsFor(GeneratedDatabase db) => [
  for (final table in db.allTables)
    ChangeLogTableSpec(
      table: table.actualTableName,
      keyColumns: [for (final column in table.$primaryKey) column.name],
      columns: [for (final column in table.$columns) column.name],
    ),
  ...changeLogRawTableSpecs,
];

/// The record id, in the form `syncRecordId` gives it.
String changeLogRecordIdSql(String prefix, List<String> keyColumns) =>
    keyColumns.map((column) => '$prefix."$column"').join(" || '|' || ");

/// The WHERE clause that finds [recordId], the inverse of
/// [changeLogRecordIdSql].
({String where, List<Variable<Object>> variables}) changeLogKeyMatch(
  ChangeLogTableSpec spec,
  String recordId,
) {
  final keys = spec.keyColumns;
  final parts = keys.length == 1 ? [recordId] : recordId.split('|');
  if (parts.length != keys.length) {
    return (
      where: '${changeLogRecordIdSql('"${spec.table}"', keys)} = ?',
      variables: [Variable<Object>(recordId)],
    );
  }
  return (
    where: keys.map((column) => '"$column" = ?').join(' AND '),
    variables: [for (final part in parts) Variable<Object>(part)],
  );
}

List<String> buildChangeLogTriggers(
  ChangeLogTableSpec spec,
  ChangeLogClass cls, {
  required int schemaVersion,
}) {
  if (cls == ChangeLogClass.excluded) return const [];
  // A key the file lacks would fail every write to this table.
  if (spec.keyColumns.isEmpty ||
      !spec.keyColumns.every(spec.columns.contains)) {
    return const [];
  }
  final tracked = cls == ChangeLogClass.tracked;
  final optIn = !tracked && changeLogOptInUpdateTables.contains(spec.table);
  final update = tracked || optIn
      ? _updateTrigger(spec, schemaVersion, optInOnly: optIn)
      : null;
  final insertsOptIn = !tracked && changeLogOptInLogsInserts(spec.table);
  return [
    if (tracked || insertsOptIn)
      _insertTrigger(spec, schemaVersion, optInOnly: insertsOptIn),
    ?update,
    _deleteTrigger(spec, schemaVersion),
  ];
}

/// True while the open operation carries a label or comes from a source that
/// asks for updates to machine rows to be recorded (see
/// [changeLogOptInUpdateTables]): the SQL of [changeLogOptsInMachineRows].
/// A sitting is matched by the start of its label with `substr`, since
/// `LIKE` would read the underscore in it as a wildcard.
String _optInOperation() {
  String quoted(Set<String> values) =>
      (values.toList()..sort()).map((v) => "'$v'").join(', ');
  const start = changeLogRecordEditLabelStart;
  return 'EXISTS (SELECT 1 FROM change_log_context c '
      'JOIN change_log_operations o ON o.id = c.operation_id '
      'WHERE c.id = 1 AND c.scope_expires_at > $_nowSql '
      'AND (o.label IN (${quoted(changeLogSeriesUpdateLabels)}) '
      'OR o.source IN (${quoted(changeLogSeriesUpdateSources)}) '
      "OR substr(o.label, 1, ${start.length}) = '$start'))";
}

String changeLogTriggersHash(List<String> statements) =>
    sha256.convert(utf8.encode(statements.join('\n'))).toString();

String _triggerName(String table, String action) =>
    '$kChangeLogTriggerPrefix${table}_$action';

String _guard(String table, String prefix) {
  final row = changeLogRowGuard(table, prefix);
  return [
    'COALESCE((SELECT suppressed_until FROM change_log_context WHERE id = 1), '
        '0) <= $_nowSql',
    ?row,
  ].join(' AND ');
}

String _eventInsert(
  ChangeLogTableSpec spec,
  String prefix,
  String action,
  int schemaVersion,
) =>
    'INSERT INTO change_log_events '
    '(operation_id, table_name, record_id, action, changed_at, '
    'schema_version) VALUES ('
    '(SELECT CASE WHEN scope_expires_at > $_nowSql THEN operation_id END '
    'FROM change_log_context WHERE id = 1), '
    "'${spec.table}', "
    '${changeLogRecordIdSql(prefix, spec.keyColumns)}, '
    "'$action', $_nowSql, $schemaVersion);";

/// [optInOnly] limits it to operations that ask for machine rows.
String _insertTrigger(
  ChangeLogTableSpec spec,
  int schemaVersion, {
  bool optInOnly = false,
}) =>
    'CREATE TRIGGER "${_triggerName(spec.table, 'i')}" '
    'AFTER INSERT ON "${spec.table}" '
    'WHEN ${_guard(spec.table, 'NEW')} '
    '${optInOnly ? 'AND ${_optInOperation()} ' : ''}'
    'BEGIN ${_eventInsert(spec, 'NEW', 'I', schemaVersion)} END';

/// Null when no column of the table is worth recording. [optInOnly] limits
/// it to operations that ask for machine-row updates.
String? _updateTrigger(
  ChangeLogTableSpec spec,
  int schemaVersion, {
  bool optInOnly = false,
}) {
  final ignored = changeLogIgnoredColumns(spec.table);
  final only = changeLogOptInUpdateColumns[spec.table];
  final columns = spec.columns
      .where((c) => !ignored.contains(c) && (only?.contains(c) ?? true))
      .toList();
  if (columns.isEmpty) return null;

  final differs = changeLogBalancedOr([
    for (final c in columns) 'OLD."$c" IS NOT NEW."$c"',
  ]);
  // One row per column rather than a JSON object, because SQLite's function
  // argument limit is below the width of `diver_settings`.
  final values = _columnRows('c, o, n', [
    for (final c in columns) "('$c', OLD.\"$c\", NEW.\"$c\")",
  ]);
  return 'CREATE TRIGGER "${_triggerName(spec.table, 'u')}" '
      'AFTER UPDATE ON "${spec.table}" '
      'WHEN ${_guard(spec.table, 'NEW')} '
      '${optInOnly ? 'AND ${_optInOperation()} ' : ''}'
      'AND ($differs) '
      'BEGIN ${_eventInsert(spec, 'NEW', 'U', schemaVersion)} '
      'INSERT INTO change_log_fields '
      '(event_id, column_name, old_value, new_value) '
      'SELECT last_insert_rowid(), c, o, n FROM $values WHERE o IS NOT n; '
      'END';
}

/// Keeps ignored columns, unlike an update, because a restore needs them.
String _deleteTrigger(ChangeLogTableSpec spec, int schemaVersion) {
  final values = _columnRows('c, o', [
    for (final c in spec.columns)
      if (!changeLogDeleteCopySkips(c)) "('$c', OLD.\"$c\")",
  ]);
  return 'CREATE TRIGGER "${_triggerName(spec.table, 'd')}" '
      'AFTER DELETE ON "${spec.table}" '
      'WHEN ${_guard(spec.table, 'OLD')} '
      'BEGIN ${_eventInsert(spec, 'OLD', 'D', schemaVersion)} '
      'INSERT INTO change_log_fields '
      '(event_id, column_name, old_value, new_value) '
      'SELECT last_insert_rowid(), c, o, NULL FROM $values '
      'WHERE o IS NOT NULL; '
      'END';
}

/// A subquery of [rows], one per column, under the column [names]: a
/// multi-row VALUES list, never a UNION ALL of SELECTs. SQLite compiles a
/// trigger when a statement that fires it is prepared, and it handles a
/// UNION ALL one recursion per arm, so a table as wide as `diver_settings`
/// overflowed the browser's sqlite3.wasm stack of about 64 KiB. The overflow
/// does not trap where it happens: it overwrites SQLite's globals and breaks
/// every later call. A VALUES list is walked in a loop however many rows it
/// has. The CTE names its columns, since a VALUES list that reads `OLD` in a
/// trigger body does not answer to its own `column1` names.
String _columnRows(String names, List<String> rows) =>
    '(WITH v($names) AS (VALUES ${rows.join(', ')}) SELECT $names FROM v)';

/// [terms] joined with OR, parenthesised as a balanced tree. SQLite walks an
/// expression recursively, and a flat `a OR b OR c` nests one level per
/// term; balanced, a table of 200 columns nests about 8. See [_columnRows]
/// for why the depth matters.
@visibleForTesting
String changeLogBalancedOr(List<String> terms) {
  // Not an assert: an empty list would split into empty halves forever.
  if (terms.isEmpty) {
    throw ArgumentError.value(terms, 'terms', 'must not be empty');
  }
  if (terms.length == 1) return terms.single;
  final middle = terms.length ~/ 2;
  return '(${changeLogBalancedOr(terms.sublist(0, middle))} OR '
      '${changeLogBalancedOr(terms.sublist(middle))})';
}
