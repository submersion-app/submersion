import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/source_duration_repair.dart';

/// v419, issue #5325: before #2448 every importer stored a source's
/// bottom time as its `duration`, which every reader takes for the runtime
/// the source recorded. The source's own entry and exit say how long it
/// recorded, and a bottom time is never longer, so a duration well short of
/// that span is the old bottom time.
void main() {
  final entry = DateTime.utc(2024, 5, 25, 13, 15, 33);

  Future<void> insertDive(AppDatabase db, String id, {int? runtime}) => db
      .into(db.dives)
      .insert(
        DivesCompanion.insert(
          id: id,
          diveDateTime: 0,
          runtime: Value(runtime),
          createdAt: 0,
          updatedAt: 0,
        ),
      );

  Future<void> insertSource(
    AppDatabase db,
    String id,
    String diveId, {
    bool isPrimary = true,
    int? mergeSourceSlot,
    int? duration,
    int? spanSeconds,
    bool hasEntry = true,
  }) => db
      .into(db.diveDataSources)
      .insert(
        DiveDataSourcesCompanion.insert(
          id: id,
          diveId: diveId,
          isPrimary: Value(isPrimary),
          mergeSourceSlot: Value(mergeSourceSlot),
          duration: Value(duration),
          entryTime: Value(hasEntry ? entry : null),
          exitTime: Value(
            spanSeconds == null
                ? null
                : entry.add(Duration(seconds: spanSeconds)),
          ),
          importedAt: DateTime.utc(2026, 5, 27),
          createdAt: DateTime.utc(2026, 5, 27),
        ),
      );

  Future<DiveDataSourcesData> rowOf(AppDatabase db, String id) => (db.select(
    db.diveDataSources,
  )..where((t) => t.id.equals(id))).getSingle();

  group('repairSourceBottomTimeDurations', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
      addTearDown(db.close);
      await insertDive(db, 'dive', runtime: 3675);
    });

    test('a bottom time stored as the duration becomes the recorded '
        'span', () async {
      // Dive #43 of #5308: 1485 s stored, entry and exit 61 min apart.
      await insertSource(db, 'old', 'dive', duration: 1485, spanSeconds: 3675);

      expect(await repairSourceBottomTimeDurations(db), 1);
      expect((await rowOf(db, 'old')).duration, 3675);
    });

    test('a duration that is the recorded span is left alone', () async {
      // A partial download: five minutes recorded, five minutes long.
      await insertSource(
        db,
        'partial',
        'dive',
        duration: 299,
        spanSeconds: 299,
      );

      expect(await repairSourceBottomTimeDurations(db), 0);
      expect((await rowOf(db, 'partial')).duration, 299);
    });

    test('a duration within a minute of the span is left alone', () async {
      await insertSource(
        db,
        'rounded',
        'dive',
        duration: 3620,
        spanSeconds: 3675,
      );

      expect(await repairSourceBottomTimeDurations(db), 0);
      expect((await rowOf(db, 'rounded')).duration, 3620);
    });

    test('a duration longer than the span is left alone: no bottom time '
        'outlasts its dive', () async {
      await insertSource(
        db,
        'longer',
        'dive',
        duration: 4000,
        spanSeconds: 3675,
      );

      expect(await repairSourceBottomTimeDurations(db), 0);
      expect((await rowOf(db, 'longer')).duration, 4000);
    });

    test('a source missing its entry or exit, or its duration, is left '
        'alone', () async {
      await insertSource(db, 'no-exit', 'dive', duration: 1485);
      await insertSource(
        db,
        'no-entry',
        'dive',
        duration: 1485,
        spanSeconds: 3675,
        hasEntry: false,
      );
      await insertSource(db, 'no-duration', 'dive', spanSeconds: 3675);

      expect(await repairSourceBottomTimeDurations(db), 0);
      expect((await rowOf(db, 'no-exit')).duration, 1485);
      expect((await rowOf(db, 'no-entry')).duration, 1485);
      expect((await rowOf(db, 'no-duration')).duration, isNull);
    });

    test('a scoped run reads only the dives it names', () async {
      await insertDive(db, 'other', runtime: 3360);
      await insertSource(db, 'here', 'dive', duration: 1485, spanSeconds: 3675);
      await insertSource(
        db,
        'there',
        'other',
        duration: 120,
        spanSeconds: 3343,
      );

      expect(await repairSourceBottomTimeDurations(db, diveIds: ['other']), 1);
      expect((await rowOf(db, 'here')).duration, 1485);
      expect((await rowOf(db, 'there')).duration, 3343);
    });

    test('a span far past the dive\'s runtime is left alone: the entry or '
        'exit is wrong, not the duration', () async {
      // An exit an hour late, as a time zone slip leaves it.
      await insertSource(
        db,
        'slipped',
        'dive',
        duration: 3675,
        spanSeconds: 3675 + 3600,
      );

      expect(await repairSourceBottomTimeDurations(db), 0);
      expect((await rowOf(db, 'slipped')).duration, 3675);
    });

    test('a span a few minutes past the dive\'s runtime is still '
        'trusted: a second computer can run longer', () async {
      await insertSource(
        db,
        'longer-computer',
        'dive',
        isPrimary: false,
        duration: 1485,
        spanSeconds: 3675 + 300,
      );

      expect(await repairSourceBottomTimeDurations(db), 1);
      expect((await rowOf(db, 'longer-computer')).duration, 3975);
    });

    test('a dive with no runtime gives nothing to check the span '
        'against', () async {
      await insertDive(db, 'no-runtime');
      await insertSource(
        db,
        'unchecked',
        'no-runtime',
        duration: 1485,
        spanSeconds: 3675,
      );

      expect(await repairSourceBottomTimeDurations(db), 0);
      expect((await rowOf(db, 'unchecked')).duration, 1485);
    });

    test('a scoped run over more dives than one chunk reaches them '
        'all', () async {
      final ids = [for (var i = 0; i < 1203; i++) 'dive-$i'];
      for (final id in ids) {
        await insertDive(db, id, runtime: 3675);
      }
      await insertSource(
        db,
        'first',
        ids.first,
        duration: 1485,
        spanSeconds: 3675,
      );
      await insertSource(
        db,
        'last',
        ids.last,
        duration: 1485,
        spanSeconds: 3675,
      );

      expect(await repairSourceBottomTimeDurations(db, diveIds: ids), 2);
      expect((await rowOf(db, 'first')).duration, 3675);
      expect((await rowOf(db, 'last')).duration, 3675);
    });

    test('a table without entry and exit times is left alone', () async {
      await db.customStatement(
        'ALTER TABLE dive_data_sources RENAME TO dive_data_sources_full',
      );
      await db.customStatement(
        'CREATE TABLE dive_data_sources '
        '(id TEXT, dive_id TEXT, duration INTEGER)',
      );
      await db.customStatement(
        "INSERT INTO dive_data_sources VALUES ('old', 'dive', 1485)",
      );

      expect(await repairSourceBottomTimeDurations(db), 0);
    });

    test('a second run finds nothing to do', () async {
      await insertSource(db, 'old', 'dive', duration: 1485, spanSeconds: 3675);

      expect(await repairSourceBottomTimeDurations(db), 1);
      expect(await repairSourceBottomTimeDurations(db), 0);
    });
  });

  group('the v419 rung', () {
    Future<int> changeLogEvents(AppDatabase db) async =>
        (await db
                .customSelect('SELECT COUNT(*) AS n FROM change_log_events')
                .getSingle())
            .read<int>('n');

    late int seededEvents;

    /// A database file at [userVersion], closed and ready to reopen, holding
    /// dive #43's source with its old bottom time, carried with a merge slot
    /// as v356 stamped it.
    Future<File> databaseAt(int userVersion) async {
      final dir = Directory.systemTemp.createTempSync('v419_source_duration');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File(p.join(dir.path, 'submersion.db'));

      final db = AppDatabase(
        NativeDatabase(file, setup: registerAppSqlFunctions),
      );
      addTearDown(db.close);
      await insertDive(db, 'dive', runtime: 3675);
      await insertSource(
        db,
        'old',
        'dive',
        isPrimary: false,
        mergeSourceSlot: 0,
        duration: 1485,
        spanSeconds: 3675,
      );
      await db.customStatement("UPDATE dive_data_sources SET hlc = 'hlc-old'");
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

    test('v419 is in the ladder and keeps the floor', () {
      expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(419));
      expect(AppDatabase.migrationVersions, contains(419));
      expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(419));
    });

    test('an upgrade gives the source its recorded span', () async {
      final db = reopen(await databaseAt(416));

      expect((await rowOf(db, 'old')).duration, 3675);
    });

    test('an upgrade then finds the lone download the old duration hid, '
        'so it can be re-parsed', () async {
      final db = reopen(await databaseAt(416));

      final row = await rowOf(db, 'old');
      expect(row.isPrimary, isTrue);
      expect(row.mergeSourceSlot, isNull);
    });

    test('the rung leaves the sync stamp and the change log alone', () async {
      final db = reopen(await databaseAt(416));

      expect((await rowOf(db, 'old')).hlc, 'hlc-old');
      expect(seededEvents, greaterThan(0), reason: 'the triggers must be live');
      expect(await changeLogEvents(db), seededEvents);
    });
  });
}
