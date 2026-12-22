import 'package:xml/xml.dart';

/// How many CNS percent one unit of a waypoint `<cns>` reading in [document]
/// stands for: 100 when the file writes fractions, 1 when it writes percents.
///
/// The UDDF spec contradicts itself here. Its prose calls the value a
/// percent, while its example writes 65% as `0.65`. Shearwater Cloud follows
/// the prose (`<cns>12</cns>`); other writers follow the example, so their
/// 10% dive was read as 0.1% (#5216).
///
/// The file is read as fractions only when every reading lies between 0 and
/// 1 and at least one has a fractional part. A percent writer's whole-number
/// readings (only 0 and 1 on a short shallow dive) stay percents, and the
/// choice is made once for the whole file rather than per dive: across a
/// logbook, a percent writer almost always has some dive above 1%, which
/// keeps that writer's low dives from being read a hundred times too high.
/// A fraction writer is read as percents only past 100% CNS, which no
/// logbook should hold.
///
/// Only `<cns>` inside a `<waypoint>` is weighed: Submersion's own
/// data-source extension has an element of the same name that always holds
/// a percent. Readings [parseUddfCnsReading] rejects are skipped.
double uddfCnsPercentPerUnit(XmlDocument document) {
  var sawFractionalReading = false;
  for (final cns in document.findAllElements('cns')) {
    if (cns.parentElement?.name.local != 'waypoint') continue;
    final value = parseUddfCnsReading(cns.innerText);
    if (value == null) continue;
    if (value > 1) return 1;
    if (value != value.truncateToDouble()) sawFractionalReading = true;
  }
  return sawFractionalReading ? 100 : 1;
}

/// A waypoint `<cns>` text as a number in the file's own unit, or null when
/// it does not parse, is not finite or is negative. CNS is never below zero,
/// so a negative value is a writer's "unknown" sentinel, and it must neither
/// be stored as CNS nor decide the file's unit.
double? parseUddfCnsReading(String text) {
  final value = double.tryParse(text.trim());
  return value != null && value.isFinite && value >= 0 ? value : null;
}

/// A waypoint `<cns>` [reading] in percent, given the file's
/// [percentPerUnit] from [uddfCnsPercentPerUnit].
///
/// A scaled fraction is rounded to nine decimal places: in binary floating
/// point 0.29 times 100 is 28.999999999999996, and that noise would be stored
/// and then printed by exports. No UDDF file writes CNS that finely, so the
/// rounding loses nothing. A percent reading is returned as it is.
double uddfCnsPercent(double reading, double percentPerUnit) {
  if (percentPerUnit == 1) return reading;
  return (reading * percentPerUnit * 1e9).round() / 1e9;
}
