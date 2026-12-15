import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/change_log/change_log_rewrites.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/rtf_notes_repair.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';

import '../../helpers/test_database.dart';

/// Issue #5754: notes a Diving Log import stored as RTF.
void main() {
  const rtf = r"{\rtf1\ansi\ansicpg1252 Mur\'e4ne\par}";
  final text = 'Mur${String.fromCharCode(0xe4)}ne';

  group('repairRtfNoteValue', () {
    test('turns an RTF note into its plain text', () {
      expect(repairRtfNoteValue('$rtf\n\nSuit: 5mm'), '$text\n\nSuit: 5mm');
    });

    test('returns anything else as it is', () {
      const plain = 'Plain note';
      expect(identical(repairRtfNoteValue(plain), plain), isTrue);
      expect(repairRtfNoteValue(null), isNull);
      expect(repairRtfNoteValue(3), 3);
    });
  });

  group('the change log after v445', () {
    for (final key in [
      'dives.notes',
      'dive_sites.description',
      'buddies.notes',
      'trips.notes',
      'equipment.notes',
      'dive_centers.notes',
    ]) {
      final [table, column] = key.split('.');

      test('$key logged before v445 is put back as plain text', () {
        expect(
          changeLogRepairedValue(
            changeLogRewrittenColumns,
            table,
            column,
            rtf,
            schemaVersion: 444,
          ),
          text,
        );
      });

      test('$key logged from v445 on is put back as logged', () {
        expect(
          changeLogRepairedValue(
            changeLogRewrittenColumns,
            table,
            column,
            rtf,
            schemaVersion: 445,
          ),
          rtf,
        );
      });

      test('$key is never refused', () {
        expect(
          changeLogValueRewritten(changeLogRewrittenColumns, table, column, 1),
          isFalse,
        );
      });
    }
  });

  group('publishing the rewrite', () {
    late AppDatabase db;

    setUp(() async {
      SyncClock.instance.reset();
      db = await setUpTestDatabase();
    });

    tearDown(() async {
      SyncClock.instance.reset();
      await tearDownTestDatabase();
    });

    Future<List<String>> pending(String entityType) async =>
        (await (db.select(
              db.syncRecords,
            )..where((t) => t.entityType.equals(entityType))).get())
            .map((r) => r.recordId)
            .toList();

    test('the backfill stamps and publishes each repaired note', () async {
      await db.customStatement(
        'INSERT INTO dives (id, dive_date_time, notes, created_at, '
        "updated_at, hlc) VALUES ('d1', 0, ?, 0, 22, 'hlc-d1')",
        [rtf],
      );
      await db.customStatement(
        "INSERT INTO buddies (id, name, notes, created_at, updated_at, hlc) "
        "VALUES ('b1', 'Ann', ?, 0, 22, 'hlc-b1')",
        [rtf],
      );

      expect(await repairRtfNotes(db, nowMs: 5000), 2);
      await SyncRepository().backfillMissingHlc();

      for (final (table, entityType, id) in [
        ('dives', 'dives', 'd1'),
        ('buddies', 'buddies', 'b1'),
      ]) {
        final row = await db
            .customSelect("SELECT notes, hlc FROM $table WHERE id = '$id'")
            .getSingle();
        expect(row.read<String>('notes'), text, reason: table);
        expect(row.read<String?>('hlc'), isNotNull, reason: table);
        expect(row.read<String?>('hlc'), isNot('hlc-$id'), reason: table);
        expect(await pending(entityType), contains(id), reason: table);
      }
    });

    test('the backfill leaves an unstamped library site alone', () async {
      await db.customStatement(
        'INSERT INTO dive_sites (id, name, description, shared_library_id, '
        "created_at, updated_at, hlc) VALUES ('s1', 'Reef', '', 'lib-1', 0, "
        '22, NULL)',
      );

      await SyncRepository().backfillMissingHlc();

      expect(await pending('diveSites'), isNot(contains('s1')));
    });

    // A row from before the HLC rollout has no stamp either, and its merge
    // falls back to updated_at. The backfill must not make it a fresh local
    // edit, which would beat a peer's newer one.
    test('the backfill leaves an unstamped row the repair did not touch '
        'alone', () async {
      await db.customStatement(
        'INSERT INTO dives (id, dive_date_time, notes, created_at, '
        "updated_at, hlc) VALUES ('d2', 0, 'plain', 0, 22, NULL)",
      );
      await db.customStatement(
        "INSERT INTO buddies (id, name, notes, created_at, updated_at, hlc) "
        "VALUES ('b2', 'Bo', 'plain', 0, 22, NULL)",
      );
      await db.customStatement(
        'INSERT INTO trips (id, name, start_date, end_date, notes, '
        "created_at, updated_at, hlc) VALUES ('t2', 'Trip', 0, 0, 'plain', "
        '0, 22, NULL)',
      );
      await db.customStatement(
        'INSERT INTO dive_sites (id, name, description, created_at, '
        "updated_at, hlc) VALUES ('s2', 'Reef', 'plain', 0, 22, NULL)",
      );
      await db.customStatement(
        'INSERT INTO dive_centers (id, name, notes, created_at, updated_at, '
        "hlc) VALUES ('c2', 'Shop', 'plain', 0, 22, NULL)",
      );

      expect(await repairRtfNotes(db, nowMs: 5000), 0);
      await SyncRepository().backfillMissingHlc();

      for (final (table, entityType, id) in [
        ('dives', 'dives', 'd2'),
        ('buddies', 'buddies', 'b2'),
        ('trips', 'trips', 't2'),
        ('dive_sites', 'diveSites', 's2'),
        ('dive_centers', 'diveCenters', 'c2'),
      ]) {
        final row = await db
            .customSelect("SELECT hlc FROM $table WHERE id = '$id'")
            .getSingle();
        expect(row.read<String?>('hlc'), isNull, reason: table);
        expect(await pending(entityType), isNot(contains(id)), reason: table);
      }
    });
  });
}
