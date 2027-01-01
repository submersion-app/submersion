import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

/// Where a dive's visibility scale comes from (issue #5543), for the line
/// the dive form shows under the chips.
enum VisibilityScaleSource { trip, parentTrip, diver }

/// The scale [trip]'s dives read on: its own usable scale, else
/// [validParent]'s, else null (the diver's own scales apply).
///
/// [validParent] is the trip's parent only when the side-trip rule accepts
/// it (`side_trips.dart`, `side_trip_sql.dart`); the caller decides that, so
/// a stale or chained link never lends a scale.
VisibilityScale? tripVisibilityScale(Trip? trip, {Trip? validParent}) =>
    trip?.visibilityScale ?? validParent?.visibilityScale;

/// Which of [trip], [validParent] or the diver supplies the scale, by the
/// same rule as [tripVisibilityScale].
VisibilityScaleSource visibilityScaleSource(Trip? trip, {Trip? validParent}) {
  if (trip?.visibilityScale != null) return VisibilityScaleSource.trip;
  if (validParent?.visibilityScale != null) {
    return VisibilityScaleSource.parentTrip;
  }
  return VisibilityScaleSource.diver;
}
