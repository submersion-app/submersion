import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/immich/immich_window.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

void main() {
  test('a dive window spans entry to exit plus the buffers', () {
    final dive = Dive(
      id: 'd',
      dateTime: DateTime.utc(2026, 5, 1, 10),
      entryTime: DateTime.utc(2026, 5, 1, 10),
      exitTime: DateTime.utc(2026, 5, 1, 10, 50),
    );
    final w = immichDiveWindow(dive, minutesBefore: 30, minutesAfter: 60);
    expect(w.start, DateTime.utc(2026, 5, 1, 9, 30));
    expect(w.end, DateTime.utc(2026, 5, 1, 11, 50));
  });

  test("a dive's media time shift moves the window onto the camera clock", () {
    final dive = Dive(
      id: 'd',
      dateTime: DateTime.utc(2026, 5, 1, 10),
      exitTime: DateTime.utc(2026, 5, 1, 11),
      mediaTimeOffsetSeconds: 3600,
    );
    final w = immichDiveWindow(dive, minutesBefore: 0, minutesAfter: 0);
    expect(w.start, DateTime.utc(2026, 5, 1, 9));
    expect(w.end, DateTime.utc(2026, 5, 1, 10));
  });

  test('a trip window covers its first to last day in full', () {
    final trip = Trip(
      id: 't',
      name: 'Red Sea',
      startDate: DateTime.utc(2026, 5, 1, 14),
      endDate: DateTime.utc(2026, 5, 8),
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final w = immichTripWindow(trip);
    expect(w.start, DateTime.utc(2026, 5, 1));
    expect(w.end, DateTime.utc(2026, 5, 8, 23, 59, 59, 999));
  });
}
