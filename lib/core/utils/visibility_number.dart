import 'package:submersion/core/utils/locale_number_symbols.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';

/// Below this, in the diver's depth unit, a visibility keeps one decimal.
///
/// Under 2 m the difference between 0.5 m and 1 m is one a diver sees and
/// logs (issue #5214); above it a decimal claims a precision no diver
/// estimates visibility to. The threshold is on the number shown, so a feet
/// diver gets the same treatment below 2 ft.
const double visibilityDecimalBelow = 2;

/// How many decimals a visibility shows, given the number in the shown unit.
int _fractionDigits(double shown) => shown < visibilityDecimalBelow ? 1 : 0;

/// [shown] rounded to its visibility precision, before any locale handling.
/// Rounded first, so 1.97 lands on 2.0 and then drops the zero to read "2".
double _rounded(double shown) =>
    double.parse(shown.toStringAsFixed(_fractionDigits(shown)));

/// Visibility rendering in the diver's depth unit, one rule for every
/// surface that shows a measured distance or a band's ends: whole units from
/// [visibilityDecimalBelow] up, one decimal below it, a trailing zero
/// dropped ("0.5m", "1m", "12m").
extension VisibilityNumber on UnitFormatter {
  /// A visibility of [meters] with the depth symbol attached, as
  /// [UnitFormatter.formatDistance] attaches it: "0.5m", "12m", "1.6ft".
  String formatVisibility(double meters) =>
      '${visibilityNumber(meters)}$depthSymbol';

  /// [formatVisibility] without the symbol, for text that places the unit
  /// itself ("under 1.5 m", "6-12m").
  String visibilityNumber(double meters) {
    final shown = convertDepth(meters);
    if (!shown.isFinite) return '';
    return localiseDoubleText(_rounded(shown), stripTrailingZero: true);
  }

  /// The text an editor seeds for a visibility of [meters], at the precision
  /// the displays use, so a stored 0.5 m reopens as "0.5", not "1".
  String visibilityInputText(double meters) {
    final shown = convertDepth(meters);
    return formatRoundedForInput(shown, _fractionDigits(shown));
  }
}
