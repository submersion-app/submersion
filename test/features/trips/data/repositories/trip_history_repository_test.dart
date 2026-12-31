import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/equipment/domain/services/dive_sensor_summary_service.dart';
import 'package:submersion/features/trips/data/repositories/trip_history_repository.dart';

import '../../../../helpers/test_database.dart';

/// The two history reads behind the scrubber margin estimates, both scoped
/// to what happened before a given instant so a past trip reads as of
/// its start.
void main() {
  late AppDatabase db;
  late TripHistoryRepository repo;

  setUp(() async {
    db = await setUpTestDatabase();
    repo = TripHistoryRepository(db: db);
  });
  tearDown(tearDownTestDatabase);

  Future<void> trip(String id, DateTime start, DateTime end) => db
      .into(db.trips)
      .insert(
        TripsCompanion.insert(
          id: id,
          name: id,
          startDate: Value(start.millisecondsSinceEpoch),
          endDate: Value(end.millisecondsSinceEpoch),
          createdAt: 1,
          updatedAt: 1,
        ),
      );

  Future<void> dive(
    String id,
    DateTime at, {
    String? tripId,
    String? diverId,
    String mode = 'oc',
    int? runtime = 3600,
    int? bottomTime,
    double? scrubber,
    int summaryStamp = 1,
    int summaryVersion = DiveSensorSummaryService.version,
    bool planned = false,
  }) async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: id,
            // Stored as the app stores dives: the wall clock, in UTC.
            diveDateTime: DateTime.utc(
              at.year,
              at.month,
              at.day,
              at.hour,
              at.minute,
            ).millisecondsSinceEpoch,
            createdAt: 1,
            updatedAt: 1,
          ).copyWith(
            tripId: Value(tripId),
            diverId: Value(diverId),
            diveMode: Value(mode),
            runtime: Value(runtime),
            bottomTime: Value(bottomTime),
            isPlanned: Value(planned),
          ),
        );
    if (scrubber != null) {
      await db
          .into(db.diveSensorSummaries)
          .insert(
            DiveSensorSummariesCompanion.insert(
              diveId: id,
              engineVersion: summaryVersion,
              sourceUpdatedAt: summaryStamp,
              computedAt: 1,
            ).copyWith(scrubberConsumedMinutes: Value(scrubber)),
          );
    }
  }

  test('dives per dive day over the recent trips, newest first', () async {
    await trip('t1', DateTime(2025, 1, 1), DateTime(2025, 1, 5));
    await trip('t2', DateTime(2025, 6, 1), DateTime(2025, 6, 3));
    await trip('t3', DateTime(2025, 9, 1), DateTime(2025, 9, 2));
    await trip('later', DateTime(2026, 7, 1), DateTime(2026, 7, 5));
    await trip('empty', DateTime(2025, 3, 1), DateTime(2025, 3, 3));
    // t1: 4 dives on 2 days.
    await dive('a', DateTime(2025, 1, 1, 9), tripId: 't1');
    await dive('b', DateTime(2025, 1, 1, 14), tripId: 't1');
    await dive('c', DateTime(2025, 1, 2, 9), tripId: 't1');
    await dive('d', DateTime(2025, 1, 2, 14), tripId: 't1');
    // t2: 3 dives on 1 day.
    await dive('e', DateTime(2025, 6, 1, 9), tripId: 't2');
    await dive('f', DateTime(2025, 6, 1, 12), tripId: 't2');
    await dive('g', DateTime(2025, 6, 1, 15), tripId: 't2');
    // t3: 1 dive.
    await dive('h', DateTime(2025, 9, 1, 9), tripId: 't3');
    // A trip after the cut-off is not history.
    await dive('i', DateTime(2026, 7, 1, 9), tripId: 'later');

    final figures = await repo.divesPerDiveDay(before: DateTime(2026, 6, 1));
    expect(figures, [1, 3, 2]);
    final two = await repo.divesPerDiveDay(
      before: DateTime(2026, 6, 1),
      limit: 2,
    );
    expect(two, [1, 3]);
  });

  test('planned dives are not history: they were never dived', () async {
    // Issue #2660: a planned dive uses no gas until it is logged, so a
    // plan left on a past trip must not raise its dives per dive day.
    await trip('t1', DateTime(2025, 1, 1), DateTime(2025, 1, 5));
    await trip('plans', DateTime(2025, 3, 1), DateTime(2025, 3, 3));
    await dive('a', DateTime(2025, 1, 1, 9), tripId: 't1');
    await dive('b', DateTime(2025, 1, 1, 14), tripId: 't1', planned: true);
    await dive('c', DateTime(2025, 1, 2, 9), tripId: 't1', planned: true);
    // A trip with only plans has no dive at all.
    await dive('p', DateTime(2025, 3, 1, 9), tripId: 'plans', planned: true);

    final figures = await repo.divesPerDiveDay(before: DateTime(2026, 6, 1));
    expect(figures, [1]);
  });

  test('a planned loop dive is not a recent CCR figure', () async {
    await dive('logged', DateTime(2026, 1, 1), mode: 'ccr', runtime: 3600);
    await dive(
      'plan',
      DateTime(2026, 1, 2),
      mode: 'ccr',
      runtime: 7200,
      planned: true,
    );
    final figures = await repo.recentRebreatherFigures(
      before: DateTime(2026, 6, 1),
    );
    expect(figures.map((f) => f.runtimeMinutes), [60]);
  });

  test('recent CCR figures keep the summary minutes and the runtime', () async {
    await dive('oc', DateTime(2026, 1, 1), mode: 'oc', scrubber: 99);
    await dive(
      'c1',
      DateTime(2026, 1, 2),
      mode: 'ccr',
      runtime: 3600,
      scrubber: 40,
    );
    await dive('c2', DateTime(2026, 1, 3), mode: 'scr', runtime: 4200);
    await dive(
      'c3',
      DateTime(2026, 2, 1),
      mode: 'ccr',
      runtime: 3000,
      scrubber: 55,
    );
    await dive('after', DateTime(2026, 9, 1), mode: 'ccr', scrubber: 10);

    final figures = await repo.recentRebreatherFigures(
      before: DateTime(2026, 6, 1),
    );
    expect(figures.map((f) => f.scrubberMinutes), [55, null, 40]);
    expect(figures.map((f) => f.runtimeMinutes), [50, 70, 60]);
    final one = await repo.recentRebreatherFigures(
      before: DateTime(2026, 6, 1),
      limit: 1,
    );
    expect(one.single.scrubberMinutes, 55);
  });

  test('a stale summary gives way to the runtime', () async {
    // A summary built before the dive's last edit, or by an older engine,
    // describes a dive that no longer exists. Its scrubber minutes must
    // not reach the median while the rebuild is pending.
    await dive(
      'edited',
      DateTime(2026, 1, 2),
      mode: 'ccr',
      scrubber: 40,
      summaryStamp: 0,
    );
    await dive(
      'old-engine',
      DateTime(2026, 1, 3),
      mode: 'ccr',
      scrubber: 45,
      summaryVersion: DiveSensorSummaryService.version - 1,
    );
    await dive('current', DateTime(2026, 1, 4), mode: 'ccr', scrubber: 50);

    final figures = await repo.recentRebreatherFigures(
      before: DateTime(2026, 6, 1),
    );
    expect(figures.map((f) => f.scrubberMinutes), [50, null, null]);
    expect(figures.map((f) => f.runtimeMinutes), [60, 60, 60]);
  });

  test('the summary stamp includes the dive series', () async {
    // Series are synced child rows that never re-stamp their dive (#1769).
    // A summary built after one arrived carries its stamp and is current;
    // one built before it is not.
    for (final (id, day, stamp) in [
      ('rebuilt', 3, 1 + 500),
      ('before', 2, 1),
    ]) {
      await dive(
        id,
        DateTime(2026, 1, day),
        mode: 'ccr',
        scrubber: 40,
        summaryStamp: stamp,
      );
      await db
          .into(db.diveTanks)
          .insert(DiveTanksCompanion.insert(id: 'tk-$id', diveId: id));
      await db
          .into(db.tankPressureSeries)
          .insert(
            TankPressureSeriesCompanion.insert(
              id: 'tp-$id',
              diveId: id,
              tankId: 'tk-$id',
              sampleCount: 1,
              startTimestamp: 0,
              endTimestamp: 60,
              codecVersion: 1,
              samples: Uint8List.fromList([1]),
              createdAt: 500,
              updatedAt: 500,
            ),
          );
    }

    final figures = await repo.recentRebreatherFigures(
      before: DateTime(2026, 6, 1),
    );
    // Newest first: the rebuilt summary counts, the older one does not.
    expect(figures.map((f) => f.scrubberMinutes), [40, null]);
  });

  test('a zero or negative duration is no figure at all', () async {
    // A zero runtime from a manual entry would drag the runtime median
    // toward zero; the next positive figure (bottom time) stands in, and a
    // dive with neither has no figure.
    await dive('zero', DateTime(2026, 1, 2), mode: 'ccr', runtime: 0);
    await dive(
      'fallback',
      DateTime(2026, 1, 3),
      mode: 'ccr',
      runtime: 0,
      bottomTime: 2400,
    );
    await dive('negative', DateTime(2026, 1, 4), mode: 'ccr', runtime: -60);

    final figures = await repo.recentRebreatherFigures(
      before: DateTime(2026, 6, 1),
    );
    expect(figures.map((f) => f.runtimeMinutes), [null, 40, null]);
  });

  test('a zero or negative scrubber figure is no figure at all', () async {
    // A stored zero would become the scrubber median and suppress the
    // runtime fallback, understating expected use.
    await dive('zero', DateTime(2026, 1, 2), mode: 'ccr', scrubber: 0);
    await dive('negative', DateTime(2026, 1, 3), mode: 'ccr', scrubber: -5);
    await dive('real', DateTime(2026, 1, 4), mode: 'ccr', scrubber: 42);
    final figures = await repo.recentRebreatherFigures(
      before: DateTime(2026, 6, 1),
    );
    expect(figures.map((f) => f.scrubberMinutes), [42, null, null]);
    expect(figures.map((f) => f.runtimeMinutes), [60, 60, 60]);
  });

  test('the cut-off is the calendar day, in any zone', () async {
    // Dives are stored as wall clock in UTC, the trip start as a local
    // midnight. The evening before counts as history; the first morning
    // does not. CI runs in UTC; run under another TZ to discriminate.
    await dive('eve', DateTime.utc(2026, 5, 31, 22), mode: 'ccr');
    await dive('dawn', DateTime.utc(2026, 6, 1, 1), mode: 'ccr');
    final figures = await repo.recentRebreatherFigures(
      before: DateTime(2026, 6, 1),
    );
    expect(figures, hasLength(1));
  });

  test('a loop dive without a runtime falls back, and is never zero', () async {
    // A hand-logged loop dive may carry only its bottom time; the rest of
    // the app reads runtime ?? bottomTime as the dive's length. A dive
    // with neither has no length to offer, and a zero would drag the
    // median down and understate the expected scrubber use.
    await dive(
      'bt',
      DateTime(2026, 1, 2),
      mode: 'ccr',
      runtime: null,
      bottomTime: 2400,
    );
    await dive('none', DateTime(2026, 1, 3), mode: 'ccr', runtime: null);
    final figures = await repo.recentRebreatherFigures(
      before: DateTime(2026, 6, 1),
    );
    expect(figures.map((f) => f.runtimeMinutes), [null, 40]);
  });

  group('shared trips', () {
    Future<void> diver(String id) => db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(id: id, name: id, createdAt: 1, updatedAt: 1),
        );

    test('counts only the requested diver\'s dives on a shared trip', () async {
      await diver('me');
      await diver('buddy');
      await db
          .into(db.trips)
          .insert(
            TripsCompanion.insert(
              id: 'shared',
              name: 'shared',
              startDate: Value(DateTime(2025, 1, 1).millisecondsSinceEpoch),
              endDate: Value(DateTime(2025, 1, 3).millisecondsSinceEpoch),
              createdAt: 1,
              updatedAt: 1,
            ).copyWith(diverId: const Value('me'), isShared: const Value(true)),
          );
      // Two of mine on one day, four of my buddy's across two.
      await dive(
        'm1',
        DateTime(2025, 1, 1, 9),
        tripId: 'shared',
        diverId: 'me',
      );
      await dive(
        'm2',
        DateTime(2025, 1, 1, 14),
        tripId: 'shared',
        diverId: 'me',
      );
      for (final (i, at) in [
        DateTime(2025, 1, 1, 10),
        DateTime(2025, 1, 1, 15),
        DateTime(2025, 1, 2, 10),
        DateTime(2025, 1, 2, 15),
      ].indexed) {
        await dive('b$i', at, tripId: 'shared', diverId: 'buddy');
      }

      // Mine: 2 dives on 1 day. Counting the buddy's would give 6 over 2.
      expect(
        await repo.divesPerDiveDay(diverId: 'me', before: DateTime(2026)),
        [2],
      );
      expect(
        await repo.divesPerDiveDay(diverId: 'buddy', before: DateTime(2026)),
        [2],
      );
    });
  });
}
