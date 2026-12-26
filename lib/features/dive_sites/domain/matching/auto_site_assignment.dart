import 'package:submersion/core/utils/geo_math.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// How long after a dive ends the phone's position still stands for it: a
/// diver who downloads at the site does so within this window (issue #5967).
const Duration kPhoneFixWindow = Duration(hours: 3);

/// How far a dive may seem to end after the phone's fix, for a dive
/// computer clock running ahead of the phone.
const Duration kPhoneFixClockLead = Duration(minutes: 30);

/// Where the position an automatic site link was made from came from.
enum AutoSitePointSource { diveComputer, phone }

/// One position the phone reported while a download ran.
class PhoneFix {
  final GeoPoint point;

  /// The radius of the phone's 68% confidence circle, in meters. Not a
  /// distance when the phone did not say: see [hasKnownAccuracy].
  final double accuracyMeters;

  /// When the fix was taken, in the wall-clock-UTC form dive times are
  /// stored in (see `wall_clock_utc.dart`), so it compares with a dive's
  /// end directly.
  final DateTime takenAtWallClock;

  const PhoneFix({
    required this.point,
    required this.accuracyMeters,
    required this.takenAtWallClock,
  });

  /// Whether the phone said how accurate this fix is. A device that gives
  /// no accuracy reports 0.0, which would otherwise pass for a perfect fix.
  bool get hasKnownAccuracy => accuracyMeters.isFinite && accuracyMeters > 0;
}

/// [point] when it is a real position: not null, not 0/0 (what a computer
/// without a fix writes), finite and within range.
GeoPoint? validGpsFix(GeoPoint? point) {
  if (point == null) return null;
  final lat = point.latitude;
  final lon = point.longitude;
  if (!lat.isFinite || !lon.isFinite) return null;
  if (lat.abs() > 90 || lon.abs() > 180) return null;
  if (lat == 0 && lon == 0) return null;
  return point;
}

/// Whether [fix] stands for a dive that ended at [diveEndWallClock]: the
/// dive ended at most [kPhoneFixWindow] before the fix (or up to
/// [kPhoneFixClockLead] after it), and the fix is at least as accurate as
/// [maxAccuracyMeters], the distance a site may lie from it.
bool phoneFixApplies(
  PhoneFix fix, {
  required DateTime diveEndWallClock,
  required double maxAccuracyMeters,
}) {
  if (!fix.hasKnownAccuracy || fix.accuracyMeters > maxAccuracyMeters) {
    return false;
  }
  if (validGpsFix(fix.point) == null) return false;
  final earliest = fix.takenAtWallClock.subtract(kPhoneFixWindow);
  final latest = fix.takenAtWallClock.add(kPhoneFixClockLead);
  return !diveEndWallClock.isBefore(earliest) &&
      !diveEndWallClock.isAfter(latest);
}

/// The position to link a downloaded dive's site from: the dive computer's
/// exit fix, else its entry fix, else [phoneFix] when it applies to the dive
/// (see [phoneFixApplies]). Null when there is none.
({GeoPoint point, AutoSitePointSource source})? autoSitePosition({
  GeoPoint? entry,
  GeoPoint? exit,
  required DateTime diveEndWallClock,
  PhoneFix? phoneFix,
  required double maxAccuracyMeters,
}) {
  final measured = validGpsFix(exit) ?? validGpsFix(entry);
  if (measured != null) {
    return (point: measured, source: AutoSitePointSource.diveComputer);
  }
  if (phoneFix != null &&
      phoneFixApplies(
        phoneFix,
        diveEndWallClock: diveEndWallClock,
        maxAccuracyMeters: maxAccuracyMeters,
      )) {
    return (point: phoneFix.point, source: AutoSitePointSource.phone);
  }
  return null;
}

/// The nearest of [sites] to [point] within [radiusMeters], or null when
/// none lies that close. The nearest wins however close the runner-up is:
/// the diver downloading at the site stands next to it (issue #5967).
({DiveSite site, double distanceMeters})? nearestSiteWithin(
  GeoPoint point,
  Iterable<DiveSite> sites, {
  required double radiusMeters,
}) {
  ({DiveSite site, double distanceMeters})? best;
  for (final site in sites) {
    final location = site.location;
    if (location == null) continue;
    final distance = distanceMeters(point, location);
    if (distance > radiusMeters) continue;
    if (best == null || distance < best.distanceMeters) {
      best = (site: site, distanceMeters: distance);
    }
  }
  return best;
}
