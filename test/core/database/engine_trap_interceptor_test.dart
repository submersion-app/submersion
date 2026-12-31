import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/engine_trap_interceptor.dart';

/// A database with no tables, for running raw statements.
class _RawDatabase extends GeneratedDatabase {
  _RawDatabase(super.e);

  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];

  @override
  int get schemaVersion => 1;
}

class _Trap {
  const _Trap();

  @override
  String toString() => 'RuntimeError: memory access out of bounds';
}

/// Fails every statement that mentions `boom` the way a broken engine
/// does, and every one that mentions `bad` the way plain SQL does.
class _Failing extends QueryInterceptor {
  Never _fail(String statement) {
    if (statement.contains('boom')) throw const _Trap();
    throw StateError('no such table: bad');
  }

  bool _fails(String statement) =>
      statement.contains('boom') || statement.contains('bad');

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _fails(statement)
      ? Future.sync(() => _fail(statement))
      : executor.runSelect(statement, args);

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _fails(statement)
      ? Future.sync(() => _fail(statement))
      : executor.runCustom(statement, args);
}

void main() {
  late int traps;
  late _RawDatabase db;

  setUp(() {
    traps = 0;
    db = _RawDatabase(
      NativeDatabase.memory()
          .interceptWith(_Failing())
          .interceptWith(EngineTrapInterceptor(() => traps++)),
    );
  });

  tearDown(() => db.close());

  test('a trap is reported and still thrown to the caller', () async {
    await expectLater(
      db.customSelect('SELECT boom').get(),
      throwsA(isA<_Trap>()),
    );
    expect(traps, 1);
  });

  test('a trap inside a transaction is reported', () async {
    await expectLater(
      db.transaction(() => db.customStatement('UPDATE boom SET x = 1')),
      throwsA(anything),
    );
    expect(traps, greaterThanOrEqualTo(1));
  });

  test('ordinary SQL errors and successes report nothing', () async {
    await expectLater(db.customSelect('SELECT bad').get(), throwsStateError);
    await db.customStatement('CREATE TABLE t (x INTEGER)');
    await db.customSelect('SELECT x FROM t').get();
    expect(traps, 0);
  });
}
