import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/trips/data/repositories/trip_reads.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

import '../../../../helpers/test_database.dart';

/// Undated trips (issue #5287) round-trip and never match a dive's day.
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  final created = DateTime(2026, 11, 1);
  Trip undated(String id) =>
      Trip(id: id, name: id, createdAt: created, updatedAt: created);

  test('an undated trip saves and reads back undated', () async {
    final repo = TripRepository();
    await repo.createTrip(undated('dream'));
    final read = await repo.getTripById('dream');
    expect(read, isNotNull);
    expect(read!.hasDates, isFalse);

    final dated = read.copyWith(
      startDate: DateTime(2027, 3, 3),
      endDate: DateTime(2027, 3, 10),
    );
    await repo.updateTrip(dated);
    expect((await repo.getTripById('dream'))!.startDate, DateTime(2027, 3, 3));

    await repo.updateTrip(dated.copyWith(startDate: null, endDate: null));
    expect((await repo.getTripById('dream'))!.hasDates, isFalse);
  });

  test('a dive day finds the dated trip, never the undated one', () async {
    final repo = TripRepository();
    await repo.createTrip(undated('dream'));
    final db = DatabaseService.instance.database;
    expect(await readTripForDate(db, DateTime.utc(2026, 11, 10, 12)), isNull);

    await repo.createTrip(
      Trip(
        id: 'bonaire',
        name: 'bonaire',
        startDate: DateTime(2026, 11, 1),
        endDate: DateTime(2026, 11, 14),
        createdAt: created,
        updatedAt: created,
      ),
    );
    expect(
      (await readTripForDate(db, DateTime.utc(2026, 11, 10, 12)))?.id,
      'bonaire',
    );
  });

  test('getAllTrips lists an undated trip', () async {
    await TripRepository().createTrip(undated('dream'));
    final all = await TripRepository().getAllTrips();
    expect(all.map((t) => t.id), contains('dream'));
  });
}
