import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/domain/ranges/metre_range.dart';

/// How big the waves were, after the Douglas sea scale (issue #5197).
///
/// Unlike visibility, the edges are fixed: a metre of swell is a rough shore
/// entry anywhere, so there is no per-diver scale. A pick is saved as the
/// metres its band covers ([range]), never as the word.
enum SwellBand {
  /// Flat calm: under 0.1 m.
  none(null, 0.1),

  /// Smooth: 0.1 to 0.5 m.
  small(0.1, 0.5),

  /// Slight: 0.5 to 1.25 m.
  medium(0.5, 1.25),

  /// Moderate and above: 1.25 m and up.
  high(1.25, null);

  const SwellBand(this._minM, this._maxM);

  final double? _minM;
  final double? _maxM;

  /// The metres this band covers, low end inclusive, high end exclusive.
  MetreRange get range => MetreRange(minM: _minM, maxM: _maxM);
}

/// Swell is shown at one decimal in the depth unit, rounded as
/// [double.toStringAsFixed] rounds it for display. Reading the tenths from
/// that same text keeps a binary tie (0.44999999999999996 shows "0.4") on
/// the side the diver sees; comparing whole tenths keeps it free of float
/// noise.
int _tenthsShown(double meters, DepthUnit unit) =>
    (double.parse(DepthUnit.meters.convert(meters, unit).toStringAsFixed(1)) *
            10)
        .round();

/// The band a typed height falls in, judged as the diver sees it: the value
/// and each edge are rounded to the precision swell is shown at, in [unit].
/// So the word always agrees with the chip captions: 4.1 ft is High because
/// High reads "4.1 ft+", although 4.1 ft is a hair under 1.25 m.
///
/// A value that is not a finite number (only a hand-edited import can carry
/// one) is banded without rounding, which would throw on it.
SwellBand swellBandForShown(double meters, DepthUnit unit) {
  if (meters.isNaN) return SwellBand.none;
  if (meters.isInfinite) return meters > 0 ? SwellBand.high : SwellBand.none;
  final shown = _tenthsShown(meters, unit);
  for (final band in SwellBand.values.reversed) {
    final low = band._minM;
    if (low == null || shown >= _tenthsShown(low, unit)) return band;
  }
  return SwellBand.none;
}

/// [meters] when an import may store it as a swell height: finite and not
/// negative. Anything else is unreadable and imports as no height, as an
/// unreadable range imports as no range ([MetreRange.tryParse]).
double? readableSwellHeight(double? meters) =>
    meters != null && meters.isFinite && meters >= 0 ? meters : null;

/// The band that wholly contains [range], or null when it crosses a band
/// edge. A chip always saves a band's exact range, so null means an imported
/// range.
SwellBand? swellBandForRange(MetreRange range) {
  for (final band in SwellBand.values) {
    final low = band._minM;
    final high = band._maxM;
    final fitsLow = low == null || (range.minM != null && range.minM! >= low);
    final fitsHigh =
        high == null || (range.maxM != null && range.maxM! <= high);
    if (fitsLow && fitsHigh) return band;
  }
  return null;
}

/// The band whose range is exactly [range], which decides the selected chip.
SwellBand? swellBandMatching(MetreRange range) {
  for (final band in SwellBand.values) {
    if (band.range == range) return band;
  }
  return null;
}
