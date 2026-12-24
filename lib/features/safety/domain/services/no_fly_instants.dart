import 'package:submersion/core/util/site_time_zone.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';

/// Reads clock digits as the phone's clock would show them.
typedef PhoneClock = DateTime Function(DateTime wallClock);

/// When [dive] ended, as a true UTC instant.
///
/// Dive times are stored as clock digits, with no word on whose clock. They
/// are read on the clock of the place the dive took place, so a flight east
/// takes nothing off a restriction, and on the phone's; the later reading
/// counts, unless it is still to come. The site's alone ends a dive hours
/// early when the phone timed it while on another zone's time, or when the
/// position resolves to the country across the water. The price is a
/// restriction that runs long after a flight west.
///
/// A dive with no position has only the phone's reading, and one still in
/// the water ends at [now], a true instant already.
DateTime noFlyEndInstant(
  NoFlyDiveInput dive, {
  required DateTime now,
  PhoneClock onPhone = fromWallClockUtc,
}) => dive.inWaterSince != null
    ? now
    : _laterInstant(dive, dive.endTime, now, onPhone);

/// When [dive] ended by the clock of its site alone, which no flight moves.
DateTime noFlySiteEndInstant(NoFlyDiveInput dive) =>
    _siteInstant(dive, dive.endTime) ?? fromWallClockUtc(dive.endTime).toUtc();

/// When the diver of an open draft entered the water, as a true UTC instant,
/// or null for a dive that is over. Read as [noFlyEndInstant] reads the end.
DateTime? noFlyInWaterInstant(
  NoFlyDiveInput dive, {
  required DateTime now,
  PhoneClock onPhone = fromWallClockUtc,
}) {
  final since = dive.inWaterSince;
  return since == null ? null : _laterInstant(dive, since, now, onPhone);
}

DateTime _laterInstant(
  NoFlyDiveInput dive,
  DateTime wallClock,
  DateTime now,
  PhoneClock onPhone,
) {
  final phone = onPhone(wallClock).toUtc();
  final site = _siteInstant(dive, wallClock);
  if (site == null) return phone;
  return phone.isAfter(site) && !phone.isAfter(now) ? phone : site;
}

DateTime? _siteInstant(NoFlyDiveInput dive, DateTime wallClock) {
  final latitude = dive.latitude;
  final longitude = dive.longitude;
  if (latitude == null || longitude == null) return null;
  return SiteTimeZone.instantFromWallClock(wallClock, latitude, longitude);
}
