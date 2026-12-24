import 'package:submersion/core/utils/bearing_degrees.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Which of the eight compass points [degrees] falls on: 0 is north, then
/// clockwise to 7, north-west. Each point owns the 45 degrees centred on it.
int cardinalIndex(double degrees) =>
    ((normalizeBearingDegrees(degrees) + 22.5) % 360) ~/ 45;

/// [degrees] as the whole number a compass shows: 0 to 359, so 359.6 is 0.
int wholeBearingDegrees(double degrees) =>
    normalizeBearingDegrees(degrees).round() % 360;

/// A bearing's three digits, as one is spoken and written ("005°").
String formatBearingDigits(double degrees) =>
    '${wholeBearingDegrees(degrees).toString().padLeft(3, '0')}°';

/// A magnetic bearing as a diver writes and says it: three digits, then the
/// compass point in the reader's language ("275° West"). The point is
/// taken from the rounded degrees, so 359.6 reads "000° North".
String formatMagneticBearing(double degrees, AppLocalizations l10n) {
  final whole = wholeBearingDegrees(degrees);
  final point = switch (cardinalIndex(whole.toDouble())) {
    0 => l10n.enum_currentDirection_north,
    1 => l10n.enum_currentDirection_northEast,
    2 => l10n.enum_currentDirection_east,
    3 => l10n.enum_currentDirection_southEast,
    4 => l10n.enum_currentDirection_south,
    5 => l10n.enum_currentDirection_southWest,
    6 => l10n.enum_currentDirection_west,
    _ => l10n.enum_currentDirection_northWest,
  };
  return '${formatBearingDigits(degrees)} $point';
}
