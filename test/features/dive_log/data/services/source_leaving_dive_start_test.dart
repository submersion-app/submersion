import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_source_removal_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_split_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_uncombine_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// Issue #5702. The v443 repair leaves a filled plan alone while a second
/// computer sits at an offset from its planned start. Once that source
/// leaves the dive, by removal, split or separation, the dive has the shape
/// the repair fixes, and every peer's sync apply of the touched dive repairs
/// it without a stamp. So the device that made the change repairs it too,
/// or it alone would go on listing the dive at the planned guess.
void main() {
  late AppDatabase db;

  setUp(() async => db = await setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  // The wall clock as UTC: planned for 09:01, dived at 08:38:20.
  final planned = DateTime.utc(2026, 12, 13, 9, 1).millisecondsSinceEpoch;
  final dived = DateTime.utc(2026, 12, 13, 8, 38, 20).millisecondsSinceEpoch;

  Future<int> startOf(String diveId) async => (await (db.select(
    db.dives,
  )..where((t) => t.id.equals(diveId))).getSingle()).diveDateTime;

  group('a filled plan worn with two computers', () {
    Future<void> seed() async {
      for (final id in ['dc-a', 'dc-b']) {
        await db
            .into(db.diveComputers)
            .insert(
              DiveComputersCompanion(
                id: Value(id),
                name: Value(id),
                createdAt: const Value(1000),
                updatedAt: const Value(1000),
              ),
            );
      }
      await db
          .into(db.dives)
          .insert(
            DivesCompanion(
              id: const Value('dive-1'),
              diveDateTime: Value(planned),
              entryTime: Value(dived),
              computerId: const Value('dc-a'),
              maxDepth: const Value(21.7),
              createdAt: const Value(1000),
              updatedAt: const Value(1000),
            ),
          );
      for (final (id, computerId, isPrimary, offset) in [
        ('src-a', 'dc-a', true, 0),
        ('src-b', 'dc-b', false, 20),
      ]) {
        await db
            .into(db.diveDataSources)
            .insert(
              DiveDataSourcesCompanion(
                id: Value(id),
                diveId: const Value('dive-1'),
                computerId: Value(computerId),
                isPrimary: Value(isPrimary),
                timeOffsetSeconds: Value(offset),
                importedAt: Value(DateTime.utc(2026, 1, 1)),
                createdAt: Value(DateTime.utc(2026, 1, 1)),
              ),
            );
      }
    }

    test('removing the offset source starts it at its entry', () async {
      await seed();

      final removal = await DiveSourceRemovalService().remove(
        diveId: 'dive-1',
        sourceId: 'src-b',
      );

      expect(await startOf('dive-1'), dived);
      // Filed with the removal, so undoing it puts the start back too.
      final logged = await db
          .customSelect(
            'SELECT e.operation_id AS op FROM change_log_fields f '
            'JOIN change_log_events e ON e.id = f.event_id '
            "WHERE e.record_id = 'dive-1' "
            "AND f.column_name = 'dive_date_time'",
          )
          .get();
      expect(logged.map((r) => r.read<String?>('op')), [removal.operationId]);
    });

    test('splitting the offset source off starts it at its entry', () async {
      await seed();

      await DiveSplitService(
        DiveRepository(),
      ).split(diveId: 'dive-1', sourceId: 'src-b');

      expect(await startOf('dive-1'), dived);
    });
  });

  test('separating a combined filled plan starts it at its entry', () async {
    await db.customStatement('PRAGMA foreign_keys = OFF');
    final dives = DiveRepository();
    final series = ProfileSeriesRepository();
    Future<void> seedImport(String id, DateTime entry) async {
      await dives.createDive(
        domain.Dive(
          id: id,
          diverId: 'diver1',
          dateTime: entry,
          entryTime: entry,
          runtime: const Duration(minutes: 30),
          maxDepth: 12,
          profile: const [
            domain.DiveProfilePoint(timestamp: 0, depth: 0),
            domain.DiveProfilePoint(timestamp: 900, depth: 12),
            domain.DiveProfilePoint(timestamp: 1800, depth: 0),
          ],
        ),
      );
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion.insert(
              id: 'src-$id',
              diveId: id,
              importedAt: DateTime.utc(2026, 7, 1),
              createdAt: DateTime.utc(2026, 7, 1),
            ).copyWith(
              isPrimary: const Value(true),
              sourceFileName: Value('$id.uddf'),
            ),
          );
    }

    await seedImport(
      'a',
      DateTime.fromMillisecondsSinceEpoch(planned, isUtc: true),
    );
    await seedImport('b', DateTime.utc(2026, 12, 13, 10, 30));
    final merged = (await DiveMergeService(dives).apply(['a', 'b'])).mergedDive;
    // The first dive was a plan filled before v443: its zero is the guess
    // and its entry the computer's start. The second segment's offset kept
    // the v443 rung off it.
    await (db.update(db.dives)..where((t) => t.id.equals(merged.id))).write(
      DivesCompanion(entryTime: Value(dived)),
    );
    expect(await series.getSeriesForDive(merged.id), isNotEmpty);

    await DiveUncombineService(dives).separate(diveId: merged.id);

    expect(await startOf(merged.id), dived);
  });
}
