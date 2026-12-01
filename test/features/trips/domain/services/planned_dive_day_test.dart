import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/services/planned_dive_day.dart';

void main() {
  final stamp = DateTime(2026, 1, 1);
  // Trip dates are stored at midnight of their first and last days; the end
  // carries a time of day here to show only the day is compared.
  final trip = Trip(
    id: 't',
    name: 'Red Sea',
    startDate: DateTime(2026, 3, 7),
    endDate: DateTime(2026, 3, 14, 18),
    createdAt: stamp,
    updatedAt: stamp,
  );

  test('today, while the trip is under way', () {
    expect(
      plannedDiveDayForTrip(trip, DateTime(2026, 3, 10, 21, 30)),
      DateTime(2026, 3, 10),
    );
  });

  test('today on the trip\'s first and last days', () {
    expect(
      plannedDiveDayForTrip(trip, DateTime(2026, 3, 7, 6)),
      DateTime(2026, 3, 7),
    );
    expect(
      plannedDiveDayForTrip(trip, DateTime(2026, 3, 14, 23, 59)),
      DateTime(2026, 3, 14),
    );
  });

  test('the first day of a trip still ahead', () {
    expect(
      plannedDiveDayForTrip(trip, DateTime(2026, 2, 20)),
      DateTime(2026, 3, 7),
    );
  });

  test('the first day of a trip already over', () {
    expect(
      plannedDiveDayForTrip(trip, DateTime(2026, 5, 1)),
      DateTime(2026, 3, 7),
    );
  });
}
