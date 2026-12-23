import 'package:submersion/features/trips/domain/entities/itinerary_day.dart';
import 'package:submersion/features/trips/domain/services/trip_dive_days.dart';

/// Pure. Whether [flight] (wall-clock-as-UTC, as `Trip.returnFlightAt` is
/// stored) leaves on the calendar day of [date].
bool isReturnFlightOn(DateTime? flight, DateTime date) =>
    flight != null && tripDay(flight) == tripDay(date);

/// Pure. The one row of [days] that carries the trip's return [flight]
/// (issue #5837): the first on the flight's date, else the latest-dated row,
/// where a flight is set and where one off the itinerary still shows. Null
/// for an empty itinerary.
ItineraryDay? returnFlightDay(List<ItineraryDay> days, DateTime? flight) {
  if (days.isEmpty) return null;
  for (final day in days) {
    if (isReturnFlightOn(flight, day.date)) return day;
  }
  return days.reduce((a, b) => b.date.isAfter(a.date) ? b : a);
}
