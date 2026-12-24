import 'package:flutter/foundation.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// How a synced column's stored value is shown. Units are always the stored
/// (metric) ones: depth in metres, pressure in bar, temperature in Celsius,
/// weight in kg, volume in litres, speed in m/s.
enum FieldKind {
  depth,

  /// Short horizontal metres in the depth unit (surface drift).
  distance,

  /// A dive's visibility in metres, in the depth unit with a decimal below 2
  /// (issue #5214), so 0.5 m and 1 m never read alike.
  visibility,

  /// One end of a swell band pick in metres, in the depth unit as the chips
  /// show it (issue #5197): 1.25 m stays 1.25 m rather than 1.3 m.
  swellEdge,

  /// Metres that may run to kilometres (track totals), auto-scaled.
  geoDistance,
  pressure,

  /// Atmospheric pressure in bar, shown the way the dive screen shows it.
  surfacePressure,
  temperature,
  weight,
  volume,

  /// A cylinder's rated capacity, stored in cubic feet (issue #800): shown as
  /// stored in cubic feet, or as litres of gas in metric.
  ratedCapacityCuft,
  speed,
  windSpeed,
  altitude,
  heightCm,
  ascentRate,

  /// A tide's vertical rate in metres per hour, signed (rising positive).
  tideRate,

  /// A gas rate in litres per minute (SAC, RMV).
  rmv,
  latitude,
  longitude,
  percent,
  fraction,
  partialPressure,
  durationSeconds,
  durationMinutes,
  durationHours,

  /// A career total in seconds (a diver's prior dive time): shown in hours
  /// and minutes, never days, as divers count logged time.
  totalDurationSeconds,

  /// A real instant, shown in the device's time zone.
  dateTime,

  /// A real instant stored as Unix seconds rather than milliseconds.
  epochSeconds,

  /// A dive computer's clock stored flagged UTC (`dives.dive_date_time`):
  /// shown as the stored digits, never shifted to the device's zone.
  wallClock,

  /// A calendar day the app wrote from a local DateTime (trips,
  /// certifications, service dates): decoded in the device's zone, the way
  /// the repositories read it back.
  date,

  /// A calendar day stored as UTC midnight (a trip day's weather, an
  /// incident date): shown as that day in every zone.
  utcDate,

  /// Calendar days stored as a JSON array of "YYYY-MM-DD" (the days of a
  /// course on a trip, issue #5913), shown as those days.
  dayList,

  /// Minutes after local midnight (opening hours).
  timeOfDay,

  /// A dive site's opening hours as stored JSON (issue #5073), shown as a
  /// summary.
  openingHours,

  /// The numbers agencies give a dive center as stored JSON (issue #5661),
  /// shown as its page shows them.
  affiliationNumbers,
  boolean,
  number,
  shortText,
  longText,
  enumValue,
  reference,
  opaque,

  /// Not in the catalogue; formatted by the value's runtime type.
  unknown,
}

/// The stored value's localized label, or null for a value this build does
/// not know (a newer peer wrote it).
typedef ConflictEnumLabeler =
    String? Function(AppLocalizations l10n, String stored);

/// What the conflict dialog knows about one column.
@immutable
class ConflictField {
  const ConflictField(this.label, this.kind, {this.enumLabel, this.nullLabel});

  final String Function(AppLocalizations l10n) label;
  final FieldKind kind;

  /// Required for [FieldKind.enumValue], ignored otherwise.
  final ConflictEnumLabeler? enumLabel;

  /// What a null value means, for a column whose null is a choice rather
  /// than nothing set, such as a fresh water visibility scale that follows
  /// the salt one (issue #5212). Null shows "Not set".
  final String Function(AppLocalizations l10n)? nullLabel;
}
