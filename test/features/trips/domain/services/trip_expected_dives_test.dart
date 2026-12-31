import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/services/trip_expected_dives.dart';

void main() {
  Trip trip({int? expected, int? perDay}) => Trip(
    id: 't',
    name: 'Trip',
    startDate: DateTime(2026, 11, 2),
    endDate: DateTime(2026, 11, 7),
    expectedDives: expected,
    divesPerDayTarget: perDay,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  test('the expected-dives override wins', () {
    expect(
      expectedTripDives(trip(expected: 12, perDay: 3), loggedDives: 9),
      12,
    );
  });

  test('else dives per day over the trip days', () {
    expect(expectedTripDives(trip(perDay: 2), loggedDives: 9), 12);
  });

  test('else the logged dives, else nothing', () {
    expect(expectedTripDives(trip(), loggedDives: 9), 9);
    expect(expectedTripDives(trip(), loggedDives: 0), isNull);
  });
}
