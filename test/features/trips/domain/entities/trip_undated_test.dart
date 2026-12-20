import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/trips/data/repositories/trip_row_mapper.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

/// A trip not dated yet (issue #5287): both dates null, never one.
void main() {
  final created = DateTime(2026, 12, 1);
  Trip undated() =>
      Trip(id: 't', name: 'Raja Ampat', createdAt: created, updatedAt: created);

  test('a trip with no dates is undated and every date reading is neutral', () {
    final trip = undated();
    final today = DateTime(2026, 12, 12);
    expect(trip.hasDates, isFalse);
    expect(trip.startDate, isNull);
    expect(trip.endDate, isNull);
    expect(trip.durationDays, isNull);
    expect(trip.isUpcoming, isFalse);
    expect(trip.isInProgress, isFalse);
    expect(trip.endsBefore(today), isFalse);
    expect(trip.startsAfter(today), isFalse);
    expect(trip.containsDate(today), isFalse);
    expect(trip.daysUntilStart, 0);
  });

  test('a trip with only one date is refused', () {
    expect(
      () => Trip(
        id: 't',
        name: 'n',
        startDate: DateTime(2027, 3, 3),
        createdAt: created,
        updatedAt: created,
      ),
      throwsA(isA<AssertionError>()),
    );
  });

  test('copyWith can clear the dates and set them again', () {
    final dated = undated().copyWith(
      startDate: DateTime(2027, 3, 3),
      endDate: DateTime(2027, 3, 10),
    );
    expect(dated.hasDates, isTrue);
    expect(dated.durationDays, 8);
    final cleared = dated.copyWith(startDate: null, endDate: null);
    expect(cleared.hasDates, isFalse);
    expect(cleared.copyWith(name: 'x').hasDates, isFalse);
    expect(dated.copyWith(name: 'x').startDate, DateTime(2027, 3, 3));
  });

  test('a stored row with only one date reads as undated', () {
    final trip = tripFromData({
      'id': 't',
      'name': 'n',
      'start_date': DateTime(2027, 3, 3).millisecondsSinceEpoch,
      'end_date': null,
      'created_at': 0,
      'updated_at': 0,
    });
    expect(trip.hasDates, isFalse);
  });
}
