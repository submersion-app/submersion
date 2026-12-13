import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart'
    show
        AppDatabase,
        DivesCompanion,
        TripChecklistItemsCompanion,
        TripChecklistsCompanion,
        TripsCompanion;
import 'package:submersion/features/trips/data/repositories/trip_date_stretch.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/data/repositories/undated_trip_dive_repair.dart';

import '../../../../helpers/test_database.dart';

/// Dives win (issue #5287): a trip with no dates that holds dives takes the
/// days of its first and last dive, whichever way it came to hold them, and
/// its checklist gets the due dates its template offsets name.
void main() {
  late AppDatabase db;
  late SyncRepository sync;
  const now = 5000;
  var diveCount = 0;

  setUp(() async {
    db = await setUpTestDatabase();
    sync = SyncRepository();
    diveCount = 0;
  });
  tearDown(tearDownTestDatabase);

  Future<void> addTrip(
    String id, {
    DateTime? start,
    DateTime? end,
    String? parent,
  }) => db
      .into(db.trips)
      .insert(
        TripsCompanion.insert(
          id: id,
          name: id,
          startDate: Value(start?.millisecondsSinceEpoch),
          endDate: Value(end?.millisecondsSinceEpoch),
          parentTripId: Value(parent),
          createdAt: 1,
          updatedAt: 1,
        ),
      );

  Future<String> addDive(String? tripId, DateTime wallClockUtc) async {
    final id = 'dive-${diveCount++}';
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: id,
            diveDateTime: wallClockUtc.millisecondsSinceEpoch,
            tripId: Value(tripId),
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    return id;
  }

  Future<({int? start, int? end})> stored(String id) async {
    final row = await (db.select(
      db.trips,
    )..where((t) => t.id.equals(id))).getSingle();
    return (start: row.startDate, end: row.endDate);
  }

  Future<void> addChecklistItem(String id, {int? offset, int? due}) async {
    await db
        .into(db.tripChecklists)
        .insertOnConflictUpdate(
          TripChecklistsCompanion.insert(
            id: 'list',
            tripId: 'dream',
            name: 'Prep',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await db
        .into(db.tripChecklistItems)
        .insert(
          TripChecklistItemsCompanion.insert(
            id: id,
            checklistId: 'list',
            title: id,
            dueOffsetDays: Value(offset),
            dueDate: Value(due),
            createdAt: 1,
            updatedAt: 1,
          ),
        );
  }

  Future<int?> dueOf(String id) async => (await (db.select(
    db.tripChecklistItems,
  )..where((t) => t.id.equals(id))).getSingle()).dueDate;

  test('an undated trip holding dives takes their days', () async {
    await addTrip('dream');
    await addDive('dream', DateTime.utc(2027, 3, 3, 22));
    await addDive('dream', DateTime.utc(2027, 3, 7, 6));

    final moved = await repairUndatedTripsWithDives(db, sync, now: now);

    expect(moved.single.tripId, 'dream');
    expect(moved.single.priorStart, isNull);
    final dates = await stored('dream');
    expect(dates.start, DateTime(2027, 3, 3).millisecondsSinceEpoch);
    expect(dates.end, DateTime(2027, 3, 7).millisecondsSinceEpoch);
    // Stamped for sync, as any stretch.
    expect(
      (await sync.getPendingRecords()).any(
        (r) => r.entityType == 'trips' && r.recordId == 'dream',
      ),
      isTrue,
    );
    expect(await repairUndatedTripsWithDives(db, sync, now: now), isEmpty);
  });

  test(
    'an undated larger trip takes the days of its side trip\'s dives',
    () async {
      await addTrip('dream');
      await addTrip(
        'side',
        start: DateTime(2027, 3, 3),
        end: DateTime(2027, 3, 4),
        parent: 'dream',
      );
      await addDive('side', DateTime.utc(2027, 3, 3, 10));

      final moved = await repairUndatedTripsWithDives(db, sync, now: now);

      expect(moved.single.tripId, 'dream');
      expect(await stored('dream'), (
        start: DateTime(2027, 3, 3).millisecondsSinceEpoch,
        end: DateTime(2027, 3, 3).millisecondsSinceEpoch,
      ));
      // The side trip already covered its dive and keeps its own days.
      expect(await stored('side'), (
        start: DateTime(2027, 3, 3).millisecondsSinceEpoch,
        end: DateTime(2027, 3, 4).millisecondsSinceEpoch,
      ));
    },
  );

  test(
    'saving an undated larger trip dates it from its side trip\'s dives',
    () async {
      final repo = TripRepository();
      await addTrip('dream');
      await addTrip(
        'side',
        start: DateTime(2027, 3, 3),
        end: DateTime(2027, 3, 4),
        parent: 'dream',
      );
      await addDive('side', DateTime.utc(2027, 3, 4, 10));

      await repo.updateTrip((await repo.getTripById('dream'))!);

      expect(
        (await repo.getTripById('dream'))!.startDate,
        DateTime(2027, 3, 4),
      );
    },
  );

  test('dated trips and undated trips without dives are left alone', () async {
    await addTrip('dream');
    await addTrip(
      'bonaire',
      start: DateTime(2027, 1, 1),
      end: DateTime(2027, 1, 8),
    );
    await addDive('bonaire', DateTime.utc(2027, 1, 3, 9));

    expect(await repairUndatedTripsWithDives(db, sync, now: now), isEmpty);
    expect(await stored('dream'), (start: null, end: null));
  });

  test('undoing the stretch of an undated trip leaves it undated', () async {
    await addTrip('dream');
    final dive = await addDive('dream', DateTime.utc(2027, 3, 3, 10));
    final stretches = await stretchTripsToCoverDives(db, sync, [
      dive,
    ], now: now);
    expect((await stored('dream')).start, isNotNull);

    await restoreStretchedTripDates(db, sync, stretches, now: now + 1);

    expect(await stored('dream'), (start: null, end: null));
  });

  test('undoing the stretch of an undated trip takes back the due dates it '
      'filled, and only those', () async {
    await addTrip('dream');
    final handSet = DateTime(2026, 12, 20).millisecondsSinceEpoch;
    await addChecklistItem('flights', offset: 1);
    await addChecklistItem('visa', offset: 30, due: handSet);
    final dive = await addDive('dream', DateTime.utc(2027, 3, 3, 10));
    final stretches = await stretchTripsToCoverDives(db, sync, [
      dive,
    ], now: now);
    expect(await dueOf('flights'), DateTime(2027, 3, 2).millisecondsSinceEpoch);

    await restoreStretchedTripDates(db, sync, stretches, now: now + 1);

    expect(await dueOf('flights'), isNull);
    expect(await dueOf('visa'), handSet);
  });

  test('saving an undated trip that has dives dates it from them', () async {
    final repo = TripRepository();
    await addTrip('dream');
    await addDive('dream', DateTime.utc(2027, 3, 5, 10));

    await repo.updateTrip((await repo.getTripById('dream'))!);

    final trip = (await repo.getTripById('dream'))!;
    expect(trip.startDate, DateTime(2027, 3, 5));
    expect(trip.endDate, DateTime(2027, 3, 5));
  });

  test('dating a trip fills the due dates its offsets name', () async {
    final repo = TripRepository();
    await addTrip('dream');
    final handSet = DateTime(2026, 12, 20).millisecondsSinceEpoch;
    await addChecklistItem('flights', offset: 60);
    await addChecklistItem('visa', offset: 30, due: handSet);
    await addChecklistItem('mask');

    final undated = (await repo.getTripById('dream'))!;
    await repo.updateTrip(
      undated.copyWith(
        startDate: DateTime(2027, 3, 3),
        endDate: DateTime(2027, 3, 10),
      ),
    );

    expect(await dueOf('flights'), DateTime(2027, 1, 2).millisecondsSinceEpoch);
    expect(await dueOf('visa'), handSet);
    expect(await dueOf('mask'), isNull);
  });

  test('clearing a trip\'s dates clears its template due dates, and dating '
      'it again fills them from the new start', () async {
    final repo = TripRepository();
    await addTrip(
      'dream',
      start: DateTime(2027, 3, 3),
      end: DateTime(2027, 3, 10),
    );
    final handSet = DateTime(2026, 12, 20).millisecondsSinceEpoch;
    await addChecklistItem(
      'flights',
      offset: 60,
      due: DateTime(2027, 1, 2).millisecondsSinceEpoch,
    );
    await addChecklistItem('passport', due: handSet);

    final dated = (await repo.getTripById('dream'))!;
    await repo.updateTrip(dated.copyWith(startDate: null, endDate: null));

    expect(await dueOf('flights'), isNull);
    expect(await dueOf('passport'), handSet);

    final undated = (await repo.getTripById('dream'))!;
    await repo.updateTrip(
      undated.copyWith(
        startDate: DateTime(2027, 6, 1),
        endDate: DateTime(2027, 6, 8),
      ),
    );

    expect(await dueOf('flights'), DateTime(2027, 4, 2).millisecondsSinceEpoch);
    expect(await dueOf('passport'), handSet);
  });

  test('a stretch that dates a trip fills its checklist too', () async {
    await addTrip('dream');
    await addChecklistItem('flights', offset: 1);
    final dive = await addDive('dream', DateTime.utc(2027, 3, 3, 10));

    await stretchTripsToCoverDives(db, sync, [dive], now: now);

    expect(await dueOf('flights'), DateTime(2027, 3, 2).millisecondsSinceEpoch);
  });
}
