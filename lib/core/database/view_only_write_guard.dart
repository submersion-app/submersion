import 'dart:async';

import 'package:drift/drift.dart';

import 'package:submersion/core/database/view_only_open_tables.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/view_only/trusted_writes.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';

const _log = LoggerService('ViewOnlyWriteGuard');

/// A change to the logbook that a view-only browser refused.
class ViewOnlyRefusal extends StateError {
  ViewOnlyRefusal(this.target)
    : super('This browser is view only; refused a write to $target');

  /// The table, or the kind of statement when no table could be read.
  final String target;
}

/// What the guard refused, for the app to tell the diver.
class ViewOnlyRefusals {
  ViewOnlyRefusals._();

  static final ViewOnlyRefusals instance = ViewOnlyRefusals._();

  final _refused = StreamController<String>.broadcast();

  /// The table of each refused write; never the values in it.
  Stream<String> get stream => _refused.stream;
}

/// Refuses every change to the logbook while [ViewOnlyMode] is on (issue
/// #4165), whichever control or job asked for it.
///
/// Three things pass: reading, the tables that never sync
/// ([viewOnlyOpenTables]), and code marked with [trustedWrites]. Anything
/// else is refused, a statement it cannot read included. Every statement is
/// looked at, reads too, because drift sends `INSERT ... RETURNING` as one.
///
/// Installed whenever a browser opens the main database and asks the mode
/// each time, so choosing view only needs no reopening. Migrations and
/// `beforeOpen` do not pass through an interceptor.
class ViewOnlyWriteGuard extends QueryInterceptor {
  static final _writeVerb = RegExp(
    r'\b(INSERT|UPDATE|DELETE|REPLACE|CREATE|DROP|ALTER|ATTACH|REINDEX)\b',
    caseSensitive: false,
  );
  static final _quotedOrComment = RegExp(
    r"'(?:[^']|'')*'|--[^\n]*|/\*.*?\*/",
    dotAll: true,
  );
  static final _chained = RegExp(r';\s*\S');
  static final _firstWord = RegExp(r'^\s*(\w+)');
  static final _written = RegExp(
    r'\b(?:INSERT\s+(?:OR\s+\w+\s+)?INTO'
    r'|REPLACE\s+INTO'
    r'|DELETE\s+FROM'
    r'|(?<!\bDO\s)UPDATE(?:\s+OR\s+\w+)?)'
    r'\s+(?:(?:"main"|main)\.)?["`\[]?(\w+)',
    caseSensitive: false,
  );

  /// Statements that change no table.
  static const _harmless = {
    'SELECT',
    'EXPLAIN',
    'ANALYZE',
    'VACUUM',
    'SAVEPOINT',
    'RELEASE',
    'ROLLBACK',
    'BEGIN',
    'COMMIT',
    'END',
  };

  /// Settings of the connection, not of the logbook.
  static final _connectionPragma = RegExp(
    r'^\s*PRAGMA\s+(?:\w+\.)?(?:[^=]*'
    r'|(?:foreign_keys|defer_foreign_keys|busy_timeout|cache_size|temp_store)'
    r'\s*=.*)$',
    caseSensitive: false,
  );

  /// What [statement] would change that a view-only browser must not, or
  /// null when it may run.
  static String? refusedTarget(String statement) {
    // Nearly every statement is a plain query; the rest is worth reading.
    if (!_writeVerb.hasMatch(statement)) {
      // One that opens with a comment has its first word behind it.
      return _refusedCommand(
        _firstWord.hasMatch(statement) ? statement : _bare(statement),
      );
    }
    final sql = _bare(statement);
    if (_chained.hasMatch(sql)) return 'several statements';
    final word = _firstWord.firstMatch(sql)?[1]?.toUpperCase();
    switch (word) {
      case 'SELECT' || 'EXPLAIN':
        return null;
      case 'WITH' || 'INSERT' || 'UPDATE' || 'DELETE' || 'REPLACE':
        final table = _written.firstMatch(sql)?[1];
        // A WITH that only reads names no table to write.
        if (table == null) return word == 'WITH' ? null : word;
        return viewOnlyOpenTables.contains(table.toLowerCase()) ? null : table;
      default:
        return _refusedCommand(sql);
    }
  }

  /// [statement] without its comments or the contents of its quoted text.
  static String _bare(String statement) => statement.replaceAllMapped(
    _quotedOrComment,
    (m) => m[0]!.startsWith("'") ? "''" : ' ',
  );

  static String? _refusedCommand(String sql) {
    final word = _firstWord.firstMatch(sql)?[1]?.toUpperCase();
    if (_harmless.contains(word) || word == 'WITH') return null;
    if (_connectionPragma.hasMatch(sql)) return null;
    return word ?? 'an unreadable statement';
  }

  void _check(String statement) {
    if (!ViewOnlyMode.instance.isActive || writesAreTrusted) return;
    final target = refusedTarget(statement);
    if (target == null) return;
    final refusal = ViewOnlyRefusal(target);
    _log.warning(refusal.message, stackTrace: StackTrace.current);
    ViewOnlyRefusals.instance._refused.add(target);
    throw refusal;
  }

  @override
  Future<void> runBatched(
    QueryExecutor executor,
    BatchedStatements statements,
  ) async {
    statements.statements.forEach(_check);
    return executor.runBatched(statements);
  }

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    _check(statement);
    return executor.runCustom(statement, args);
  }

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    _check(statement);
    return executor.runInsert(statement, args);
  }

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    _check(statement);
    return executor.runUpdate(statement, args);
  }

  @override
  Future<int> runDelete(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    _check(statement);
    return executor.runDelete(statement, args);
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    _check(statement);
    return executor.runSelect(statement, args);
  }
}
