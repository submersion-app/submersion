import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

/// Pure. Earliest start first; a trip with no dates (issue #5287) after
/// every dated one, by name.
int compareTripStarts(Trip a, Trip b) {
  final aStart = a.startDate, bStart = b.startDate;
  if (aStart != null && bStart != null) return aStart.compareTo(bStart);
  if (aStart != null) return -1;
  if (bStart != null) return 1;
  return compareUndatedTrips(a, b);
}

/// Pure. Trips with no dates by name, case and accents ignored, then by when each was
/// made, so the order holds still while the diver plans.
int compareUndatedTrips(Trip a, Trip b) {
  final byName = compareTextForSort(a.name, b.name);
  return byName != 0 ? byName : a.createdAt.compareTo(b.createdAt);
}
