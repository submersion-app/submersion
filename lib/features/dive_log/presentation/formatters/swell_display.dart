import 'package:submersion/core/domain/ranges/metre_range.dart';
import 'package:submersion/core/domain/swell/swell_band.dart';
import 'package:submersion/core/utils/swell_number.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// On-screen rendering of a dive's swell (issue #5197): a height with the
/// band it falls in, or the range a band pick saved.

/// Localized name of a swell band.
String swellBandName(SwellBand band, AppLocalizations l10n) => switch (band) {
  SwellBand.none => l10n.enum_swellBand_none,
  SwellBand.small => l10n.enum_swellBand_small,
  SwellBand.medium => l10n.enum_swellBand_medium,
  SwellBand.high => l10n.enum_swellBand_high,
};

/// A swell range as text: "0.5-1.25 m", "under 0.1 m" or "1.25 m+".
String formatSwellRange(
  MetreRange range,
  AppLocalizations l10n,
  UnitFormatter units,
) {
  final unit = units.depthSymbol;
  final min = range.minM;
  final max = range.maxM;
  if (min == null) {
    return l10n.visibility_range_under(units.swellRangeNumber(max!), unit);
  }
  if (max == null) {
    return l10n.visibility_range_atLeast(units.swellRangeNumber(min), unit);
  }
  return l10n.visibility_range_between(
    units.swellRangeNumber(min),
    units.swellRangeNumber(max),
    unit,
  );
}

/// A swell height as shown, one decimal in the depth unit, with its band:
/// "0.8m · Medium".
String formatSwellHeight(
  double meters,
  AppLocalizations l10n,
  UnitFormatter units,
) {
  final band = swellBandForShown(meters, units.settings.depthUnit);
  return '${units.formatDepth(meters)} · ${swellBandName(band, l10n)}';
}

/// A swell range with the band that wholly holds it, or the range alone when
/// it crosses an edge (only an imported range can).
String formatSwellRangeWithBand(
  MetreRange range,
  AppLocalizations l10n,
  UnitFormatter units,
) {
  final text = formatSwellRange(range, l10n, units);
  final band = swellBandForRange(range);
  return band == null ? text : '$text · ${swellBandName(band, l10n)}';
}

/// A dive's swell as one line of text, or null when it has none. A height
/// wins over a range, which only an older device's sync can leave together.
String? formatDiveSwell({
  required Dive dive,
  required AppLocalizations l10n,
  required UnitFormatter units,
}) {
  if (dive.swellHeight case final meters?) {
    return formatSwellHeight(meters, l10n, units);
  }
  if (dive.swellRange case final range?) {
    return formatSwellRangeWithBand(range, l10n, units);
  }
  return null;
}
