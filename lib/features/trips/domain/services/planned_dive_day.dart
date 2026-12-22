import 'package:submersion/features/trips/domain/entities/trip.dart';

/// The day a dive planned from [trip] starts on: [today] while the trip is
/// under way, and the trip's first day otherwise, whether the trip is still
/// ahead or already over. [today] for a trip with no dates (issue #5287).
///
/// Only days are compared, as [Trip.containsDate] compares them. The result
/// is the bare date; the new dive keeps its own time of day.
DateTime plannedDiveDayForTrip(Trip trip, DateTime today) {
  final day = trip.containsDate(today) ? today : trip.startDate ?? today;
  return DateTime(day.year, day.month, day.day);
}
