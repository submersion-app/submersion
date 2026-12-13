import 'dart:io';

import 'package:drift/drift.dart' show Value, Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_start_time_repair.dart';

/// v442: filling a planned dive or a draft from a dive computer download put
/// the computer's start in `entry_time` only, so the dive list kept showing
/// the planned guess from `dive_date_time` (issue #5702). The rung starts each
/// logged dive at its entry time where the two disagree on the same day. It
/// leaves the sync clocks alone and writes nothing to the diver's change log,
/// because the diver changed nothing.
void main() {
  late int seededEvents;

  Future<int> changeLogEvents(AppDatabase db) async =>
      (await db
              .customSelect('SELECT COUNT(*) AS n FROM change_log_events')
              .getSingle())
          .read<int>('n');

  // Dive times are the wall clock as UTC milliseconds.
  int at(int day, int hour, int minute) =>
      DateTime.utc(2026, 12, day, hour, minute).millisecondsSinceEpoch;

  final planned = at(13, 9, 1);
  final dived = at(13, 8, 38);

  /// Each dive as seeded: its start, its entry time, and its flags.
  final seeded =
      <String, ({int start, int? entry, bool isPlanned, bool isDraft})>{
        // The issue: a filled plan, its guess left on the row.
        'filled': (
          start: planned,
          entry: dived,
          isPlanned: false,
          isDraft: false,
        ),
        // Not dived yet, so its own start is the only one it has.
        'plan': (start: planned, entry: dived, isPlanned: true, isDraft: false),
        'draft': (
          start: planned,
          entry: dived,
          isPlanned: false,
          isDraft: true,
        ),
        // A day apart is not the shape a fill left.
        'other day': (
          start: at(12, 9, 1),
          entry: dived,
          isPlanned: false,
          isDraft: false,
        ),
        // An entry a zone offset off the start is a time read in the wrong
        // zone, not a fill: moving the start would put the list wrong too.
        'zone shift': (
          start: dived,
          entry: dived - const Duration(hours: 2).inMilliseconds,
          isPlanned: false,
          isDraft: false,
        ),
        // Set as primary keeps the zero and puts the new primary at its
        // offset, its start the entry time; the zero is right.
        'offset source': (
          start: planned,
          entry: dived,
          isPlanned: false,
          isDraft: false,
        ),
        'no entry': (
          start: planned,
          entry: null,
          isPlanned: false,
          isDraft: false,
        ),
        'agreeing': (
          start: dived,
          entry: dived,
          isPlanned: false,
          isDraft: false,
        ),
      };

  final repaired = <String, int>{
    'filled': dived,
    'plan': planned,
    'draft': planned,
    'other day': at(12, 9, 1),
    'zone shift': dived,
    'offset source': planned,
    'no entry': planned,
    'agreeing': dived,
  };

  Future<void> seed(AppDatabase db) async {
    for (final MapEntry(key: id, value: d) in seeded.entries) {
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: id,
              diveDateTime: d.start,
              entryTime: Value(d.entry),
              isPlanned: Value(d.isPlanned),
              isDraft: Value(d.isDraft),
              createdAt: 0,
              updatedAt: 22,
              hlc: Value('hlc-$id'),
            ),
          );
    }
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('offset-source'),
            diveId: const Value('offset source'),
            isPrimary: const Value(true),
            timeOffsetSeconds: const Value(30),
            importedAt: Value(DateTime.utc(2026, 12, 13)),
            createdAt: Value(DateTime.utc(2026, 12, 13)),
          ),
        );
  }

  /// A database file holding the seeded dives, stamped at [userVersion] and
  /// closed, ready to reopen. The change log triggers stay, as they are in a
  /// real library, so the upgrade has to get past them.
  Future<File> databaseAt(int userVersion) async {
    final dir = Directory.systemTemp.createTempSync('v442_dive_start_time');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'submersion.db'));

    final db = AppDatabase(
      NativeDatabase(file, setup: registerAppSqlFunctions),
    );
    // Closed below before the reopen; this covers a failure on the way
    // there, so the temp directory is not left with an open handle.
    addTearDown(db.close);
    await seed(db);
    seededEvents = await changeLogEvents(db);
    await db.customStatement('PRAGMA user_version = $userVersion');
    await db.close();
    return file;
  }

  AppDatabase reopen(File file) {
    final db = AppDatabase(
      NativeDatabase(file, setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);
    return db;
  }

  AppDatabase memory() {
    final db = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);
    return db;
  }

  Future<Map<String, Object?>> dive(AppDatabase db, String id) async =>
      (await db
              .customSelect(
                'SELECT dive_date_time, updated_at, hlc FROM dives '
                'WHERE id = ?',
                variables: [Variable<String>(id)],
              )
              .getSingle())
          .data;

  Future<Map<String, int>> starts(AppDatabase db) async => {
    for (final id in seeded.keys)
      id: (await dive(db, id))['dive_date_time']! as int,
  };

  test('v442 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(442));
    expect(AppDatabase.migrationVersions, contains(442));
  });

  test('a logged dive starts at its entry time on the same day', () async {
    final db = reopen(await databaseAt(441));

    expect(await starts(db), repaired);
  });

  test('the rung leaves the sync clocks alone', () async {
    final db = reopen(await databaseAt(441));

    final row = await dive(db, 'filled');
    expect(row['updated_at'], 22);
    expect(row['hlc'], 'hlc-filled');
  });

  test('the rung adds nothing to the change log', () async {
    final db = reopen(await databaseAt(441));

    expect(seededEvents, greaterThan(0), reason: 'the triggers must be live');
    expect(await changeLogEvents(db), seededEvents);
  });

  test('the repair reports the dives it rewrote, once', () async {
    final db = memory();
    await seed(db);

    expect(await repairDiveStartTimes(db), 1);
    expect(await starts(db), repaired);
    expect(await repairDiveStartTimes(db), 0);
  });

  test('the repair reads only the dives it is given', () async {
    final db = memory();
    await seed(db);
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'peer',
            diveDateTime: planned,
            entryTime: Value(dived),
            createdAt: 0,
            updatedAt: 22,
          ),
        );

    expect(await repairDiveStartTimes(db, diveIds: ['peer', 'plan']), 1);
    expect((await dive(db, 'peer'))['dive_date_time'], dived);
    expect((await dive(db, 'filled'))['dive_date_time'], planned);
    expect(await repairDiveStartTimes(db, diveIds: const []), 0);
  });

  test('the repair reads every dive of a payload past one chunk', () async {
    final db = memory();
    final ids = [for (var i = 0; i < 1201; i++) 'peer-$i'];
    for (final id in ids) {
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: id,
              diveDateTime: planned,
              entryTime: Value(dived),
              createdAt: 0,
              updatedAt: 22,
            ),
          );
    }

    expect(await repairDiveStartTimes(db, diveIds: ids), ids.length);
    expect((await dive(db, ids.last))['dive_date_time'], dived);
  });
}
