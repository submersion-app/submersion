import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/trips/data/repositories/trip_reads.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

import '../../../../helpers/test_database.dart';

/// The trip reads take the database they read, so a reader with a database
/// of its own finds its trips there and not in the app's (#5191).
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Future<void> trip(String id, {required int startDay, required int endDay}) =>
      TripRepository().createTrip(
        Trip(
          id: id,
          name: id,
          startDate: DateTime(2026, 11, startDay),
          endDate: DateTime(2026, 11, endDay),
          createdAt: DateTime(2026, 11, 1),
          updatedAt: DateTime(2026, 11, 1),
        ),
      );

  test('reads trips from the database it is given', () async {
    await trip('bonaire', startDay: 1, endDay: 14);
    final seeded = DatabaseService.instance.database;
    // The app now has an empty database; the seeded one is read directly.
    DatabaseService.instance.setTestDatabase(createTestDatabase());
    addTearDown(seeded.close);

    expect((await readTripById(seeded, 'bonaire'))?.id, 'bonaire');
    expect(
      (await readTripForDate(seeded, DateTime.utc(2026, 11, 10, 12)))?.id,
      'bonaire',
    );
    expect(await TripRepository().getTripById('bonaire'), isNull);
  });

  test('a date covered by no trip finds none', () async {
    await trip('bonaire', startDay: 1, endDay: 14);
    final db = DatabaseService.instance.database;

    expect(await readTripForDate(db, DateTime.utc(2026, 11, 20, 12)), isNull);
    expect(await readTripById(db, 'gone'), isNull);
  });

  test('overlapping trips give the one that started last', () async {
    await trip('long', startDay: 1, endDay: 14);
    await trip('short', startDay: 9, endDay: 11);
    final db = DatabaseService.instance.database;

    expect(
      (await readTripForDate(db, DateTime.utc(2026, 11, 10, 12)))?.id,
      'short',
    );
  });
}
