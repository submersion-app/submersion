import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';

/// Another writer (a sync, a second page) that gets in between a read and
/// the write that relies on it: once armed, its statements run right after
/// the first matching read made outside a transaction. A read made inside
/// the writing transaction leaves no such gap, and nothing runs.
class WriteAfterRead extends QueryInterceptor {
  bool Function(String statement, List<Object?> args)? _after;
  List<String> _writes = const [];

  void arm({
    required bool Function(String statement, List<Object?> args) after,
    required List<String> writes,
  }) {
    _after = after;
    _writes = writes;
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final rows = await executor.runSelect(statement, args);
    final after = _after;
    if (after != null &&
        executor is! TransactionExecutor &&
        after(statement, args)) {
      _after = null;
      for (final write in _writes) {
        await executor.runCustom(write, const []);
      }
    }
    return rows;
  }
}

/// `setUpTestDatabase` with [writer] watching its reads.
Future<AppDatabase> setUpInterceptedTestDatabase(
  QueryInterceptor writer,
) async {
  final db = AppDatabase(
    NativeDatabase.memory(setup: registerAppSqlFunctions).interceptWith(writer),
  );
  DatabaseService.instance.setTestDatabase(db);
  return db;
}
