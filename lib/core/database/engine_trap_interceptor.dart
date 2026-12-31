import 'package:drift/drift.dart';

import 'package:submersion/core/database/engine_failure.dart';

/// Calls [onTrap] when a statement or transaction step fails because the
/// browser's SQLite engine trapped ([isWasmEngineTrap]), then rethrows as
/// before. A trap leaves sqlite3.wasm broken for the life of the page, so
/// the app has to know to offer a reload rather than a retry (issue #5174).
///
/// Only the failure is looked at; nothing about a statement that succeeds
/// changes, and the error the caller sees is the original one.
class EngineTrapInterceptor extends QueryInterceptor {
  EngineTrapInterceptor(this._onTrap);

  final void Function() _onTrap;

  Future<T> _watch<T>(Future<T> Function() run) async {
    try {
      return await run();
    } catch (error) {
      if (isWasmEngineTrap(error)) _onTrap();
      rethrow;
    }
  }

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) =>
      _watch(() => executor.ensureOpen(user));

  @override
  Future<void> commitTransaction(TransactionExecutor inner) =>
      _watch(inner.send);

  @override
  Future<void> rollbackTransaction(TransactionExecutor inner) =>
      _watch(inner.rollback);

  @override
  Future<void> runBatched(
    QueryExecutor executor,
    BatchedStatements statements,
  ) => _watch(() => executor.runBatched(statements));

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _watch(() => executor.runCustom(statement, args));

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _watch(() => executor.runInsert(statement, args));

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _watch(() => executor.runUpdate(statement, args));

  @override
  Future<int> runDelete(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _watch(() => executor.runDelete(statement, args));

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _watch(() => executor.runSelect(statement, args));
}
