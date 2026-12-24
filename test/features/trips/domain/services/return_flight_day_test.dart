import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/trips/domain/entities/itinerary_day.dart';
import 'package:submersion/features/trips/domain/services/return_flight_day.dart';

ItineraryDay _row(String id, int day) => ItineraryDay(
  id: id,
  tripId: 't',
  dayNumber: day - 5,
  date: DateTime(2026, 3, day),
  dayType: DayType.diveDay,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  final days = [_row('d6', 6), _row('d7', 7), _row('d8', 8)];

  group('returnFlightDay', () {
    test('is the last day while no flight is set', () {
      expect(returnFlightDay(days, null)!.id, 'd8');
    });

    test('is the day the flight falls on', () {
      final flight = DateTime.utc(2026, 3, 7, 14, 30);
      expect(returnFlightDay(days, flight)!.id, 'd7');
    });

    test('is the last day for a flight on a date with no row', () {
      expect(returnFlightDay(days, DateTime.utc(2026, 3, 9, 10))!.id, 'd8');
    });

    test('is the latest date, whatever order the rows are in', () {
      expect(returnFlightDay(days.reversed.toList(), null)!.id, 'd8');
    });

    test('is the last day of a trip that ends before its last row', () {
      final end = DateTime(2026, 3, 7);
      expect(returnFlightDay(days, null, tripEnd: end)!.id, 'd7');
      expect(
        returnFlightDay(days, DateTime.utc(2026, 3, 9), tripEnd: end)!.id,
        'd7',
      );
      // Still the flight's own day, where it has a row past the trip.
      expect(
        returnFlightDay(days, DateTime.utc(2026, 3, 8, 9), tripEnd: end)!.id,
        'd8',
      );
    });

    test('is the last row when every row is after the trip', () {
      expect(
        returnFlightDay(days, null, tripEnd: DateTime(2026, 3, 1))!.id,
        'd8',
      );
    });

    test('is one row when two share the date', () {
      final twins = [...days, _row('d7-twin', 7)];
      expect(returnFlightDay(twins, DateTime.utc(2026, 3, 7, 9))!.id, 'd7');
    });

    test('is none for an empty itinerary', () {
      expect(returnFlightDay(const [], DateTime.utc(2026, 3, 7)), isNull);
    });
  });

  group('isReturnFlightOn', () {
    test('reads the flight as wall clock, just after midnight', () {
      final flight = DateTime.utc(2026, 3, 8, 0, 30);
      expect(isReturnFlightOn(flight, DateTime(2026, 3, 8)), isTrue);
      expect(isReturnFlightOn(flight, DateTime(2026, 3, 7)), isFalse);
    });

    test('is false with no flight', () {
      expect(isReturnFlightOn(null, DateTime(2026, 3, 7)), isFalse);
    });
  });
}
