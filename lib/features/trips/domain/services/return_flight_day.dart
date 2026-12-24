import 'package:submersion/features/trips/domain/entities/itinerary_day.dart';
import 'package:submersion/features/trips/domain/services/trip_dive_days.dart';

/// Pure. Whether [flight] (wall-clock-as-UTC, as `Trip.returnFlightAt` is
/// stored) leaves on the calendar day of [date].
bool isReturnFlightOn(DateTime? flight, DateTime date) =>
    flight != null && tripDay(flight) == tripDay(date);

/// Pure. The one row of [days] that carries the trip's return [flight]
/// (issue #5837): the first on the flight's date, else the trip's last day,
/// where a flight is set and where one off the itinerary still shows. Null
/// for an empty itinerary.
///
/// The itinerary keeps a day with a place or notes after the trip is
/// shortened past it, so the last day is the latest row up to [tripEnd], and
/// the latest of all only when every row is later.
ItineraryDay? returnFlightDay(
  List<ItineraryDay> days,
  DateTime? flight, {
  DateTime? tripEnd,
}) {
  if (days.isEmpty) return null;
  for (final day in days) {
    if (isReturnFlightOn(flight, day.date)) return day;
  }
  final inTrip = [
    for (final day in days)
      if (tripEnd == null || !tripDay(day.date).isAfter(tripDay(tripEnd))) day,
  ];
  return (inTrip.isEmpty ? days : inTrip).reduce(
    (a, b) => b.date.isAfter(a.date) ? b : a,
  );
}
