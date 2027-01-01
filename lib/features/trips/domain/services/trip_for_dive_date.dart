import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/services/trip_dive_days.dart';

/// Pure. The trip among [trips] whose dates cover the calendar day of a dive
/// at [diveDateTime], or null when none does.
///
/// Days are compared, not instants. A dive keeps its wall-clock time in UTC
/// components, so its day is read from those; a trip's dates are local
/// calendar days, start and end inclusive. Comparing epoch milliseconds
/// instead would drop a dive made after midnight's instant on the last day,
/// and shift every dive by the device's offset.
///
/// When trips overlap, the one that started last wins, as with the trip a
/// new dive is offered in the dive editor; of two starting at the same
/// instant, the larger id, as `TripRepository.findTripForDate` orders them,
/// so every import and the import review name the same trip (#3022).
Trip? tripForDiveDate(DateTime diveDateTime, Iterable<Trip> trips) {
  final wall = diveDateTime.toUtc();
  final day = DateTime(wall.year, wall.month, wall.day);
  Trip? best;
  DateTime? bestStart;
  for (final trip in trips) {
    // A trip with no dates covers no day (issue #5287).
    final start = trip.startDate, end = trip.endDate;
    if (start == null || end == null) continue;
    if (day.isBefore(tripDay(start)) || day.isAfter(tripDay(end))) {
      continue;
    }
    if (best == null ||
        start.isAfter(bestStart!) ||
        (start.isAtSameMomentAs(bestStart) && trip.id.compareTo(best.id) > 0)) {
      best = trip;
      bestStart = start;
    }
  }
  return best;
}
