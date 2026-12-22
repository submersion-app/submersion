import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/locale_number_symbols.dart';
import 'package:submersion/core/utils/unit_formatter.dart';

/// Swell band edges in the diver's depth unit (issue #5197).
extension SwellNumber on UnitFormatter {
  /// One end of a swell range, without the symbol. The band edges are exact
  /// in metres (1.25 m must not read "1.3 m"), so metres keep up to two
  /// decimals with trailing zeros dropped; feet keep one, the precision the
  /// feet banding is judged at ("4.1 ft+").
  String swellRangeNumber(double meters) {
    final shown = convertDepth(meters);
    if (!shown.isFinite) return '';
    final digits = settings.depthUnit == DepthUnit.meters ? 2 : 1;
    final rounded = double.parse(shown.toStringAsFixed(digits));
    return localiseDoubleText(rounded, stripTrailingZero: true);
  }
}
