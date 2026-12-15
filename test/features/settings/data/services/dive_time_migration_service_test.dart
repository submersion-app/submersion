import 'package:drift/drift.dart'
    show BooleanExpressionOperators, OrderingTerm, Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/pre_dive/data/services/checklist_dive_linker.dart';
import 'package:submersion/features/settings/data/services/dive_time_migration_service.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/test_database.dart';

/// Records the dives the service asks to relink, and the Change Log entry
/// each ask is filed under, and links nothing.
class _RecordingLinker implements ChecklistDiveLinker {
  final calls = <({String diveId, String? diverId, DateTime diveStart})>[];
  final operationIds = <String?>[];

  @override
  Future<bool> autoLinkForDive({
    required String diveId,
    required String? diverId,
    required DateTime diveStart,
  }) async {
    calls.add((diveId: diveId, diverId: diverId, diveStart: diveStart));
    operationIds.add(ChangeLogScope.currentOperationId);
    return false;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('DiveTimeMigrationService', () {
    group('computeShiftedEpoch', () {
      test('shifts epoch forward by positive hours', () {
        // 8:00 AM UTC
        final epoch = DateTime.utc(2024, 6, 15, 8, 0).millisecondsSinceEpoch;
        final shifted = DiveTimeMigrationService.computeShiftedEpoch(epoch, 3);
        final dt = DateTime.fromMillisecondsSinceEpoch(shifted, isUtc: true);
        expect(dt.hour, 11);
      });

      test('shifts epoch backward by negative hours', () {
        final epoch = DateTime.utc(2024, 6, 15, 8, 0).millisecondsSinceEpoch;
        final shifted = DiveTimeMigrationService.computeShiftedEpoch(epoch, -5);
        final dt = DateTime.fromMillisecondsSinceEpoch(shifted, isUtc: true);
        expect(dt.hour, 3);
      });

      test('handles date boundary crossing', () {
        final epoch = DateTime.utc(2024, 6, 15, 23, 0).millisecondsSinceEpoch;
        final shifted = DiveTimeMigrationService.computeShiftedEpoch(epoch, 3);
        final dt = DateTime.fromMillisecondsSinceEpoch(shifted, isUtc: true);
        expect(dt.day, 16);
        expect(dt.hour, 2);
      });
    });

    group('applyOffset', () {
      late AppDatabase db;
      final entry = DateTime.utc(2026, 7, 1, 10);

      setUp(() async {
        await setUpTestDatabase();
        db = DatabaseService.instance.database;
        await DiveRepository().createDive(
          domain.Dive(id: 'd1', dateTime: entry, entryTime: entry),
        );
        for (final (id, primary) in [('uddf', true), ('dc', false)]) {
          await db
              .into(db.diveDataSources)
              .insert(
                DiveDataSourcesCompanion(
                  id: Value(id),
                  diveId: const Value('d1'),
                  isPrimary: Value(primary),
                  entryTime: Value(entry),
                  importedAt: Value(entry),
                  createdAt: Value(entry),
                ),
              );
        }
        await db.delete(db.syncRecords).go();
      });
      tearDown(() {
        applyGlobalTestDefaults();
        return tearDownTestDatabase();
      });

      Future<DateTime?> sourceEntry(String id) async => (await (db.select(
        db.diveDataSources,
      )..where((t) => t.id.equals(id))).getSingle()).entryTime;

      test('moves the dive and its primary source together (#3655)', () async {
        await DiveTimeMigrationService(
          db,
        ).applyOffset(diveIds: ['d1'], hours: 2);

        final shifted = entry.add(const Duration(hours: 2));
        expect((await DiveRepository().getDiveById('d1'))!.entryTime, shifted);
        expect((await sourceEntry('uddf'))!.isAtSameMomentAs(shifted), isTrue);
        // Another computer's clock is its own and is left alone.
        expect((await sourceEntry('dc'))!.isAtSameMomentAs(entry), isTrue);
      });

      test('marks the dive and the moved source pending for sync', () async {
        await DiveTimeMigrationService(
          db,
        ).applyOffset(diveIds: ['d1'], hours: 2);

        final pending = await db.select(db.syncRecords).get();
        expect(
          {for (final r in pending) '${r.entityType}/${r.recordId}'},
          {'dives/d1', 'diveDataSources/uddf'},
        );
      });

      test('stretches the trip of a dive moved to another day', () async {
        await db
            .into(db.trips)
            .insert(
              TripsCompanion.insert(
                id: 't1',
                name: 'Trip',
                startDate: Value(DateTime(2026, 7, 1).millisecondsSinceEpoch),
                endDate: Value(DateTime(2026, 7, 1).millisecondsSinceEpoch),
                createdAt: 1,
                updatedAt: 1,
              ),
            );
        await (db.update(db.dives)..where((t) => t.id.equals('d1'))).write(
          const DivesCompanion(tripId: Value('t1')),
        );

        // 10:00 plus 16 hours is 02:00 the next day.
        await DiveTimeMigrationService(
          db,
          scheduleRefresh: (_) {},
        ).applyOffset(diveIds: ['d1'], hours: 16);

        final trip = await (db.select(
          db.trips,
        )..where((t) => t.id.equals('t1'))).getSingle();
        expect(
          trip.endDate,
          DateTime(2026, 7, 2).millisecondsSinceEpoch,
          reason: 'the trip now covers the day the dive moved to',
        );
      });

      test('queues a rescan and a forced refresh of the moved dives', () async {
        final queued = <Set<String>>[];

        await DiveTimeMigrationService(
          db,
          scheduleRefresh: (ids) => queued.add(ids.toSet()),
        ).applyOffset(diveIds: ['d1', 'gone'], hours: 3);

        // A clock_offset finding left open would offer the same three
        // hours again, and moving the dive twice.
        expect(queued, [
          {'d1'},
        ]);
      });

      test('relinks checklist runs against the moved start', () async {
        final linker = _RecordingLinker();

        await DiveTimeMigrationService(
          db,
          checklistLinker: linker,
          scheduleRefresh: (_) {},
        ).applyOffset(diveIds: ['d1'], hours: 2);

        expect(linker.calls, hasLength(1));
        expect(linker.calls.single.diveId, 'd1');
        expect(
          linker.calls.single.diveStart.isAtSameMomentAs(
            entry.add(const Duration(hours: 2)),
          ),
          isTrue,
        );
      });

      test('files the relinks under the move\'s Change Log entry', () async {
        final linker = _RecordingLinker();

        await DiveTimeMigrationService(
          db,
          checklistLinker: linker,
          scheduleRefresh: (_) {},
        ).applyOffset(diveIds: ['d1'], hours: 2);

        // The newest event of the dive is the move; the first, its creation.
        final events =
            await (db.select(db.changeLogEvents)
                  ..where(
                    (t) =>
                        t.tableName_.equals('dives') & t.recordId.equals('d1'),
                  )
                  ..orderBy([(t) => OrderingTerm.desc(t.id)]))
                .get();
        final moveEntry = events.first.operationId;
        expect(moveEntry, isNotNull);
        expect(linker.operationIds, [moveEntry]);
      });
    });
  });
}
