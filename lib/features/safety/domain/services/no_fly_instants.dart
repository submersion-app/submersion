import 'package:submersion/core/util/site_time_zone.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';

/// When [dive] ended, as a true UTC instant.
///
/// Dive times are stored as the clock digits the diver saw, with no zone.
/// They are read in the zone of the place the dive took place, so a flight
/// to another zone moves nothing; a dive with no position is read in the
/// phone's zone (`DiveWorkoutMapper` does the same for Apple Health).
///
/// A dive still in the water ends at [now], a true instant already.
DateTime noFlyEndInstant(NoFlyDiveInput dive, {required DateTime now}) =>
    dive.inWaterSince != null ? now : _instant(dive, dive.endTime);

/// When the diver of an open draft entered the water, as a true UTC instant,
/// or null for a dive that is over.
DateTime? noFlyInWaterInstant(NoFlyDiveInput dive) {
  final since = dive.inWaterSince;
  return since == null ? null : _instant(dive, since);
}

DateTime _instant(NoFlyDiveInput dive, DateTime wallClock) {
  final latitude = dive.latitude;
  final longitude = dive.longitude;
  if (latitude == null || longitude == null) {
    return fromWallClockUtc(wallClock).toUtc();
  }
  return SiteTimeZone.instantFromWallClock(wallClock, latitude, longitude);
}
