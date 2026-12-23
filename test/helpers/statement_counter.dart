import 'package:drift/drift.dart';

/// Counts the statements a database runs, the ones of its open included:
/// drift hands `beforeOpen` an executor of its own, which a plain
/// [QueryInterceptor] never sees.
///
/// With [failOn], a statement containing that text throws instead of running.
class StatementCounter extends QueryInterceptor {
  StatementCounter({this.failOn});

  final String? failOn;
  final List<String> statements = [];

  Future<T> _count<T>(String statement, Future<T> Function() run) {
    statements.add(statement);
    final failOn = this.failOn;
    if (failOn != null && statement.contains(failOn)) {
      throw StateError('StatementCounter refused: $failOn');
    }
    return run();
  }

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) =>
      executor.ensureOpen(_InterceptedUser(user, this));

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _count(statement, () => executor.runCustom(statement, args));

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _count(statement, () => executor.runInsert(statement, args));

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _count(statement, () => executor.runUpdate(statement, args));

  @override
  Future<int> runDelete(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _count(statement, () => executor.runDelete(statement, args));

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _count(statement, () => executor.runSelect(statement, args));
}

class _InterceptedUser implements QueryExecutorUser {
  _InterceptedUser(this._user, this._interceptor);

  final QueryExecutorUser _user;
  final QueryInterceptor _interceptor;

  @override
  int get schemaVersion => _user.schemaVersion;

  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) =>
      _user.beforeOpen(executor.interceptWith(_interceptor), details);
}
