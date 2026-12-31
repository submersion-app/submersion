import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/view_only_open_tables.dart';
import 'package:submersion/core/database/view_only_write_guard.dart';
import 'package:submersion/core/view_only/trusted_writes.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';

import '../../helpers/global_test_defaults.dart';

/// The guard on a database of its own, with a synced table (`buddies`) and
/// one that never syncs (`sync_metadata`).
class _Db extends GeneratedDatabase {
  _Db(super.e);
  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];
  @override
  int get schemaVersion => 1;
}

void main() {
  late _Db db;

  setUp(() async {
    db = _Db(NativeDatabase.memory().interceptWith(ViewOnlyWriteGuard()));
    for (final table in ['buddies', 'sync_metadata']) {
      await db.customStatement(
        'CREATE TABLE $table (id TEXT PRIMARY KEY, name TEXT)',
      );
    }
    await db.customStatement("INSERT INTO buddies VALUES ('b1', 'Ann')");
    ViewOnlyMode.instance.debugActive = true;
  });

  tearDown(() async {
    await db.close();
    applyGlobalTestDefaults();
  });

  Future<List<String>> names() async => [
    for (final r
        in await db.customSelect('SELECT name FROM buddies ORDER BY id').get())
      r.read<String>('name'),
  ];

  final refused = throwsA(isA<ViewOnlyRefusal>());

  group('a write to the logbook is refused:', () {
    final writes = <String, Future<void> Function()>{
      'insert': () => db.customInsert("INSERT INTO buddies VALUES ('b2','B')"),
      'insert or replace': () =>
          db.customInsert("INSERT OR REPLACE INTO buddies VALUES ('b1','B')"),
      'replace': () =>
          db.customStatement("REPLACE INTO buddies VALUES ('b1','B')"),
      'upsert': () => db.customInsert(
        "INSERT INTO buddies VALUES ('b1','B') "
        "ON CONFLICT(id) DO UPDATE SET name = 'B'",
      ),
      'update': () => db.customUpdate("UPDATE buddies SET name = 'B'"),
      'update or ignore': () =>
          db.customUpdate("UPDATE OR IGNORE \"buddies\" SET name = 'B'"),
      'delete': () =>
          db.customUpdate('DELETE FROM buddies', updateKind: UpdateKind.delete),
      'a returning insert read as a query': () => db
          .customSelect("INSERT INTO buddies VALUES ('b2','B') RETURNING id")
          .get(),
      'a write behind a WITH': () => db.customStatement(
        "WITH x AS (SELECT 'b2' AS i) INSERT INTO buddies SELECT i, 'B' FROM x",
      ),
      'a write behind a comment': () =>
          db.customStatement('/* note */ DELETE FROM buddies -- end'),
      'a second statement': () => db.customStatement(
        "INSERT INTO sync_metadata VALUES ('m','x'); DELETE FROM buddies",
      ),
      'a schema change': () => db.customStatement('DROP TABLE buddies'),
      'a batch with one of them': () => db.batch((b) {
        b.customStatement("INSERT INTO sync_metadata VALUES ('m', 'x')");
        b.customStatement("UPDATE buddies SET name = 'B'");
      }),
      'one in a transaction': () => db.transaction(() async {
        await db.customStatement("INSERT INTO sync_metadata VALUES ('m','x')");
        await db.customStatement('DELETE FROM buddies');
      }),
    };
    for (final MapEntry(key: name, value: write) in writes.entries) {
      test(name, () async {
        await expectLater(write(), refused);
        expect(await names(), ['Ann']);
      });
    }
  });

  test('a refused write takes its transaction back with it', () async {
    await expectLater(
      db.transaction(() async {
        await db.customStatement("INSERT INTO sync_metadata VALUES ('m','x')");
        await db.customStatement('DELETE FROM buddies');
      }),
      refused,
    );
    final left = await db.customSelect('SELECT * FROM sync_metadata').get();
    expect(left, isEmpty);
  });

  test('reading and tables that never sync are open', () async {
    await db.customStatement('PRAGMA foreign_keys = ON');
    await db.customStatement("INSERT INTO sync_metadata VALUES ('m', 'a;b')");
    await db.customUpdate("UPDATE sync_metadata SET name = 'y'");
    await db.batch(
      (b) => b.customStatement("INSERT INTO sync_metadata VALUES ('n', 'x')"),
    );
    final rows = await db
        .customSelect('WITH m AS (SELECT * FROM sync_metadata) SELECT * FROM m')
        .get();
    expect(rows, hasLength(2));
  });

  test('a read that opens with a comment is still a read', () async {
    final rows = await db.customSelect("""
        -- stats-scope-exempt: shows what the diver's list shows
        /* and; another */
        SELECT name FROM buddies
        """).get();
    expect(rows, hasLength(1));
  });

  test('trusted code writes, in transactions and batches too', () async {
    await trustedWrites(TrustedWriter.sync, () async {
      await db.transaction(() async {
        await db.customStatement("INSERT INTO buddies VALUES ('b2', 'Bo')");
        await db.batch(
          (b) => b.customStatement("INSERT INTO buddies VALUES ('b3', 'Cy')"),
        );
      });
    });
    expect(await names(), ['Ann', 'Bo', 'Cy']);
  });

  test("a diver's write during a sync is still refused", () async {
    final gate = Completer<void>();
    final sync = trustedWrites(
      TrustedWriter.sync,
      () => db.transaction(() async {
        await db.customStatement("INSERT INTO buddies VALUES ('b2', 'Bo')");
        await gate.future;
      }),
    );
    final mine = expectLater(
      db.customStatement('DELETE FROM buddies'),
      refused,
    );
    gate.complete();
    await Future.wait([sync, mine]);
    expect(await names(), ['Ann', 'Bo']);
  });

  test('nothing is refused while the browser can edit', () async {
    ViewOnlyMode.instance.debugActive = false;
    await db.customStatement('DELETE FROM buddies');
    expect(await names(), isEmpty);
  });

  test('a refusal is reported by table, without the values', () async {
    final heard = <String?>[];
    final sub = ViewOnlyRefusals.instance.stream.listen(heard.add);
    addTearDown(sub.cancel);
    await expectLater(
      db.customStatement("UPDATE buddies SET name = 'Secret'"),
      refused,
    );
    await pumpEventQueue();
    expect(heard, ['buddies']);
  });

  test('the open tables are exactly the ones that never sync', () {
    final app = AppDatabase(NativeDatabase.memory());
    addTearDown(app.close);
    final synced = {
      for (final target in SyncRepository.hlcTargets.values) target.table,
      // Syncs, and has no clock of its own to be listed by.
      'equipment_findings',
    };
    expect(viewOnlyOpenTables, {
      for (final table in app.allTables)
        if (!synced.contains(table.actualTableName)) table.actualTableName,
      // Made with raw SQL, so the schema does not list it.
      'dive_profile_series_history',
    });
  });
}
