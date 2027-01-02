/// Utilities for the first-sync date cutoff (see
/// docs/design/specs/2026-08-04-first-sync-date-cutoff-design.md).
///
/// The Shearwater petrel-family fingerprint is the dive start timestamp: a
/// big-endian u32 ticks value that round-trips to Dart through
/// dc_datetime_gmtime and DateTime.utc. Synthesizing a fingerprint from a
/// cutoff date lets the driver's timestamp floor skip older dives without
/// any plugin API changes.
library;

/// The date a "Re-import all dives" prompt starts on (issue #6420): the start
/// of the day three months before [now], or the last day of that month when
/// it is shorter.
///
/// Not the newest logged dive, the first-sync default, which would leave
/// nothing to import again.
DateTime reimportCutoffDefault(DateTime now) {
  final sameDay = DateTime.utc(now.year, now.month - 3, now.day);
  final monthEnd = DateTime.utc(now.year, now.month - 2, 0);
  return sameDay.isAfter(monthEnd) ? monthEnd : sameDay;
}

/// The cutoff that downloads the dives from [date] on. A download keeps what
/// starts after its cutoff, so a dive at [date] itself, 00:00:00 included,
/// needs one just before it.
DateTime reimportCutoff(DateTime date) =>
    date.subtract(const Duration(seconds: 1));

/// The date a [cutoff] from [reimportCutoff] was made for.
DateTime reimportDate(DateTime cutoff) =>
    cutoff.add(const Duration(seconds: 1));

/// Ticks for [t]'s wallclock fields, independent of its isUtc flag.
///
/// Downloaded dive times are reassembled as DateTime.utc from the device's
/// wallclock fields; using the same convention here makes cutoff ticks
/// comparable to device ticks.
int shearwaterWallclockTicks(DateTime t) =>
    DateTime.utc(
      t.year,
      t.month,
      t.day,
      t.hour,
      t.minute,
      t.second,
    ).millisecondsSinceEpoch ~/
    1000;

/// Hex fingerprint (8 chars, big-endian u32) for [cutoff].
String synthesizeShearwaterFingerprint(DateTime cutoff) =>
    shearwaterWallclockTicks(cutoff).toRadixString(16).padLeft(8, '0');

/// Whether this vendor/product pair uses the shearwater_petrel backend,
/// whose fingerprint is a timestamp (Predator uses the older backend).
bool supportsTimestampFingerprintFloor({String? vendor, String? product}) {
  if (vendor == null || product == null) return false;
  if (vendor.trim().toLowerCase() != 'shearwater') return false;
  return !product.toLowerCase().contains('predator');
}
