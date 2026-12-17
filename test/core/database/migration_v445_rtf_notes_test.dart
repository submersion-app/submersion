import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// v445 (issue #5754): the Diving Log importer stored each comment as its
/// RTF source, with umlauts spelled as `\'hh` escapes. The rung rewrites
/// every such note to its plain text as an edit the next sync publishes
/// (its stamp cleared for backfillMissingHlc), and leaves every other row
/// as it was.
void main() {
  late int seededEvents;

  const rtf =
      r"{\rtf1\ansi\ansicpg1252{\fonttbl{\f0\fcharset0 Segoe UI;}}"
      r"\pard\plain\f0 Mur\'e4ne, Schildkr\'f6ten\par}";
  const text = 'Mur\u00e4ne, Schildkr\u00f6ten';

  /// Each table's RTF row as seeded, and as the rung should leave it: the
  /// lines the importer joined around the comment are kept.
  final cases = <String, ({String column, String before, String after})>{
    'dives': (
      column: 'notes',
      before: '$rtf\n\nSuit: Nassanzug',
      after: '$text\n\nSuit: Nassanzug',
    ),
    'dive_sites': (
      column: 'description',
      before: 'Water type: Chlorinated\n$rtf',
      after: 'Water type: Chlorinated\n$text',
    ),
    'buddies': (column: 'notes', before: rtf, after: text),
    'trips': (column: 'notes', before: rtf, after: text),
    'equipment': (column: 'notes', before: rtf, after: text),
    'dive_centers': (
      column: 'notes',
      before: 'Type: Dive Center\n$rtf',
      after: 'Type: Dive Center\n$text',
    ),
  };

  Future<int> changeLogEvents(AppDatabase db) async =>
      (await db
              .customSelect('SELECT COUNT(*) AS n FROM change_log_events')
              .getSingle())
          .read<int>('n');

  /// Seeds an `rtf` row and a `plain` row in each table, plus a library
  /// site holding RTF.
  Future<void> seed(AppDatabase db) async {
    for (final id in ['rtf', 'plain']) {
      String note(String table) =>
          id == 'rtf' ? cases[table]!.before : 'Plain note';
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: id,
              diveDateTime: 0,
              notes: Value(note('dives')),
              createdAt: 0,
              updatedAt: 22,
              hlc: Value('hlc-$id'),
            ),
          );
      await db
          .into(db.diveSites)
          .insert(
            DiveSitesCompanion.insert(
              id: id,
              name: id,
              description: Value(note('dive_sites')),
              createdAt: 0,
              updatedAt: 22,
              hlc: Value('hlc-$id'),
            ),
          );
      await db
          .into(db.buddies)
          .insert(
            BuddiesCompanion.insert(
              id: id,
              name: id,
              notes: Value(note('buddies')),
              createdAt: 0,
              updatedAt: 22,
              hlc: Value('hlc-$id'),
            ),
          );
      await db
          .into(db.trips)
          .insert(
            TripsCompanion.insert(
              id: id,
              name: id,
              notes: Value(note('trips')),
              createdAt: 0,
              updatedAt: 22,
              hlc: Value('hlc-$id'),
            ),
          );
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: id,
              name: id,
              type: 'fins',
              notes: Value(note('equipment')),
              createdAt: 0,
              updatedAt: 22,
              hlc: Value('hlc-$id'),
            ),
          );
      await db
          .into(db.diveCenters)
          .insert(
            DiveCentersCompanion.insert(
              id: id,
              name: id,
              notes: Value(note('dive_centers')),
              createdAt: 0,
              updatedAt: 22,
              hlc: Value('hlc-$id'),
            ),
          );
    }
    await db
        .into(db.diveSites)
        .insert(
          DiveSitesCompanion.insert(
            id: 'library',
            name: 'library',
            description: const Value(rtf),
            sharedLibraryId: const Value('lib-1'),
            createdAt: 0,
            updatedAt: 22,
            hlc: const Value('hlc-library'),
          ),
        );
  }

  Future<File> databaseAt(int userVersion) async {
    final dir = Directory.systemTemp.createTempSync('v445_rtf_notes');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'submersion.db'));
    final db = AppDatabase(
      NativeDatabase(file, setup: registerAppSqlFunctions),
    );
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

  Future<Map<String, Object?>> row(
    AppDatabase db,
    String table,
    String column,
    String id,
  ) async =>
      (await db
              .customSelect(
                'SELECT "$column" AS note, updated_at, hlc FROM "$table" '
                "WHERE id = '$id'",
              )
              .getSingle())
          .data;

  test('v445 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(445));
    expect(AppDatabase.migrationVersions, contains(445));
  });

  test('every RTF note becomes its plain text, as an edit', () async {
    final db = reopen(await databaseAt(443));

    for (final MapEntry(key: table, value: c) in cases.entries) {
      final repaired = await row(db, table, c.column, 'rtf');
      expect(repaired['note'], c.after, reason: table);
      expect(repaired['hlc'], isNull, reason: table);
      expect(repaired['updated_at']! as int, greaterThan(22), reason: table);
    }
  });

  // The pending mark is what lets backfillMissingHlc tell a rewritten row
  // from one unstamped since before the HLC rollout, which it leaves alone.
  test('each rewritten note is marked pending, and only those', () async {
    final db = reopen(await databaseAt(443));

    final pending = await db
        .customSelect(
          "SELECT id FROM sync_records WHERE sync_status = 'pending'",
        )
        .get();
    expect(pending.map((r) => r.read<String>('id')).toSet(), {
      'dives_rtf',
      'diveSites_rtf',
      'buddies_rtf',
      'trips_rtf',
      'equipment_rtf',
      'diveCenters_rtf',
    });
  });

  test('a plain note keeps its text and its stamp', () async {
    final db = reopen(await databaseAt(443));

    for (final MapEntry(key: table, value: c) in cases.entries) {
      final plain = await row(db, table, c.column, 'plain');
      expect(plain['note'], 'Plain note', reason: table);
      expect(plain['hlc'], 'hlc-plain', reason: table);
      expect(plain['updated_at'], 22, reason: table);
    }
  });

  test('a library site is left to its library', () async {
    final db = reopen(await databaseAt(443));

    final library = await row(db, 'dive_sites', 'description', 'library');
    expect(library['note'], rtf);
    expect(library['hlc'], 'hlc-library');
  });

  test('a library already at v445 is not rewritten again', () async {
    final db = reopen(await databaseAt(445));

    final dive = await row(db, 'dives', 'notes', 'rtf');
    expect(dive['note'], cases['dives']!.before);
    expect(dive['hlc'], 'hlc-rtf');
  });

  test('the rung adds nothing to the change log', () async {
    final db = reopen(await databaseAt(443));

    expect(await changeLogEvents(db), seededEvents);
  });
}
