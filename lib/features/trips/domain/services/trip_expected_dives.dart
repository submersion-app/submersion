import 'package:submersion/features/trips/domain/entities/trip.dart';

/// How many dives a trip is expected to hold, for estimating its costs from
/// a centre's prices (issue #5286): the trip's own expected-dives value
/// (shared with the scrubber margin estimate), else its dives-per-day target
/// over its days, else the dives logged on it so far. Null when none of
/// these says, for the diver to type.
int? expectedTripDives(Trip trip, {required int loggedDives}) {
  if (trip.expectedDives case final expected? when expected > 0) {
    return expected;
  }
  if (trip.divesPerDayTarget case final perDay? when perDay > 0) {
    return perDay * trip.durationDays;
  }
  return loggedDives > 0 ? loggedDives : null;
}
