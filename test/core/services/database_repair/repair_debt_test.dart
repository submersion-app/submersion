import 'dart:async';

import 'package:drift/drift.dart' show ApplyInterceptor;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/open_check/open_check_store.dart';
import 'package:submersion/core/services/database_repair/repair_debt.dart';

import '../../../helpers/statement_counter.dart';

/// Rows that arrive while the app runs are repaired when they have arrived,
/// and a mark in the database covers a process that dies first (issue #6053).
void main() {
  late StatementCounter statements;
  late AppDatabase db;

  AppDatabase openDatabase([StatementCounter? counter]) => AppDatabase(
    NativeDatabase.memory(
      setup: registerAppSqlFunctions,
    ).interceptWith(counter ?? StatementCounter()),
  );
  Future<bool> owed(AppDatabase db) async =>
      (await OpenCheckStore.read(db)).repairsOwed;

  /// A dive with samples and no data source, as an old file import leaves it.
  Future<void> arrive(AppDatabase db, String id) async {
    await db.customStatement(
      'INSERT INTO dives (id, dive_date_time, created_at, updated_at) '
      "VALUES ('$id', 1, 1, 1)",
    );
    await db.customStatement(
      'INSERT INTO dive_profile_series (id, dive_id, is_primary, '
      'sample_count, start_timestamp, end_timestamp, max_depth, first_depth, '
      'last_depth, codec_version, samples, created_at, updated_at) VALUES '
      "('p-$id', '$id', 1, 0, 0, 0, 0, 0, 0, 1, x'00', 1, 1)",
    );
  }

  Future<int> sources(AppDatabase db) async =>
      (await db.customSelect('SELECT id FROM dive_data_sources').get()).length;

  setUp(() async {
    statements = StatementCounter();
    db = openDatabase(statements);
    expect(await owed(db), isFalse);
  });
  tearDown(() => db.close());

  test('marks before the body runs, repairs and clears after it', () async {
    final result = await RepairDebt.guard(db, () async {
      expect(await owed(db), isTrue);
      await arrive(db, 'd1');
      return 7;
    });

    expect(result, 7);
    expect(await sources(db), 1);
    expect(await owed(db), isFalse);
  });

  test('a body that throws still settles, and its error comes out', () async {
    await expectLater(
      RepairDebt.guard<void>(db, () async {
        await arrive(db, 'd1');
        throw const FormatException('half way');
      }),
      throwsFormatException,
    );
    expect(await sources(db), 1);
    expect(await owed(db), isFalse);
  });

  test('a failing repair leaves the mark', () async {
    await RepairDebt.guard(db, () async {
      statements.failOn = 'INSERT OR IGNORE INTO dive_data_sources';
      await arrive(db, 'd1');
    });
    expect(await owed(db), isTrue);

    statements.failOn = null;
    await RepairDebt.guard(db, () async {});
    expect(await sources(db), 1);
    expect(await owed(db), isFalse);
  });

  test('overlapping jobs clear the mark when the last one ends', () async {
    final first = Completer<void>();
    final second = Completer<void>();
    final a = RepairDebt.guard(db, () => first.future);
    final b = RepairDebt.guard(db, () => second.future);

    first.complete();
    await a;
    expect(await owed(db), isTrue);

    second.complete();
    await b;
    expect(await owed(db), isFalse);
  });

  test('a job that ends leaves a half-written import alone', () async {
    final importing = Completer<void>();
    final import = RepairDebt.guard(db, () async {
      await arrive(db, 'd1');
      await importing.future;
      // The importer's own source row, written after the dive's samples.
      await db.customStatement(
        'INSERT INTO dive_data_sources (id, dive_id, is_primary, '
        "imported_at, created_at) VALUES ('own', 'd1', 1, 1, 1)",
      );
    });
    await RepairDebt.guard(db, () async {});
    expect(await sources(db), 0);
    expect(await owed(db), isTrue);

    importing.complete();
    await import;
    expect(await sources(db), 1);
    expect(await owed(db), isFalse);
  });

  test('repairs already running stop for an import that starts', () async {
    final settling = (await RepairDebt.begin(db)).settle();
    final import = await RepairDebt.begin(db);
    await arrive(db, 'd1');
    await settling;
    expect(await sources(db), 0);
    expect(await owed(db), isTrue);

    await import.settle();
    expect(await sources(db), 1);
    expect(await owed(db), isFalse);
  });

  test('rows of a job that starts and ends during the repairs are repaired '
      'too', () async {
    final settling = (await RepairDebt.begin(db)).settle();
    await RepairDebt.guard(db, () => arrive(db, 'd1'));
    await settling;
    expect(await sources(db), 1);
    expect(await owed(db), isFalse);
  });

  test('an abandoned debt keeps the mark for the next open', () async {
    (await RepairDebt.begin(db)).abandon();
    expect(await owed(db), isTrue);
  });

  test('a row left to the next open while the last debt closes keeps the '
      'mark', () async {
    final debt = await RepairDebt.begin(db);
    final writing = Completer<void>();
    final commit = Completer<void>();
    final write = db.transaction(() async {
      await db.customSelect('SELECT 1').get();
      writing.complete();
      await commit.future;
      await RepairDebt.leaveToNextOpen(db);
    });
    await writing.future;

    // Its clear waits for the write, which leaves a debt of its own.
    final closing = debt.close(repaired: true);
    commit.complete();
    await write;
    await closing;
    expect(await owed(db), isTrue);
  });

  test('a job that came after the repairs of a debt keeps the mark', () async {
    final debt = await RepairDebt.begin(db);
    await debt.runAlone(() async {});
    // Its holder leaves the repairs to the debt still open.
    await RepairDebt.guard(db, () => arrive(db, 'd1'));

    await debt.close(repaired: true);
    expect(await sources(db), 0);
    expect(await owed(db), isTrue);
  });

  test('settling twice does nothing the second time', () async {
    final debt = await RepairDebt.begin(db);
    await debt.settle();
    final other = await RepairDebt.begin(db);
    await debt.settle();
    expect(await owed(db), isTrue);
    await other.settle();
    expect(await owed(db), isFalse);
  });

  test('a database closed meanwhile is left alone, and so is the one '
      'opened in its place', () async {
    final old = openDatabase();
    final debt = await RepairDebt.begin(old);
    await OpenCheckStore.setRepairsOwed(db, true);
    await old.close();

    await debt.settle();
    expect(await owed(db), isTrue);
  });

  test('without a database the body just runs', () async {
    expect(await RepairDebt.guard(null, () async => 3), 3);
  });
}
