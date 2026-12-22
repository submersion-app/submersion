import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/domain/visibility/visibility_range.dart';
import 'package:submersion/core/utils/elapsed_duration_format.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/utils/swell_number.dart';
import 'package:submersion/core/utils/visibility_number.dart';

/// Extension providing display string formatting for [DiveField] raw values.
extension DiveFieldFormatter on DiveField {
  /// Format a raw value (from [extractFromDive] or [extractFromSummary])
  /// as a display string, applying unit conversions as needed.
  String formatValue(dynamic value, UnitFormatter units) {
    if (value == null) return '--';

    switch (this) {
      case DiveField.maxDepth:
      case DiveField.avgDepth:
      case DiveField.swellHeight:
        // A band pick (issue #5197) extracts its range.
        if (value is MetreRange) {
          return _compactRange(value, units, units.swellRangeNumber);
        }
        return units.formatDepth(value as double?);

      case DiveField.visibility:
        // Measured dives extract a metric double; pre-v144 dives extract the
        // legacy bucket's label, which is already display-ready.
        if (value is double) return units.formatVisibility(value);
        if (value is VisibilityRange) {
          return _compactRange(value, units, units.visibilityNumber);
        }
        return value.toString();

      case DiveField.waterTemp:
      case DiveField.airTemp:
        return units.formatTemperature(value as double?);

      case DiveField.altitude:
        return units.formatAltitude(value as double?);

      case DiveField.surfacePressure:
        return units.formatBarometricPressure(value as double?);

      case DiveField.startPressure:
      case DiveField.endPressure:
        return units.formatPressure(value as double?);

      case DiveField.sac:
        return value is double ? units.formatSac(value) : '--';

      case DiveField.rmv:
        return value is double ? units.formatRmv(value) : '--';

      case DiveField.gasConsumed:
        return units.formatVolume(value as double?);

      case DiveField.totalWeight:
        return units.formatWeight(value as double?);

      case DiveField.windSpeed:
        return units.formatWindSpeed(value as double?);

      case DiveField.humidity:
        if (value is double) {
          return '${value.toStringAsFixed(0)}%';
        }
        return '--';

      case DiveField.bottomTime:
      case DiveField.runtime:
      case DiveField.surfaceInterval:
        return _formatDuration(value);

      case DiveField.dateTime:
        return units.formatDateTimeBullet(value as DateTime?);

      case DiveField.gradientFactorLow:
      case DiveField.gradientFactorHigh:
        if (value is int) {
          return '$value%';
        }
        return '--';

      case DiveField.setpointLow:
      case DiveField.setpointHigh:
      case DiveField.setpointDeco:
        if (value is double) {
          return '${value.toStringAsFixed(2)} bar';
        }
        return '--';

      case DiveField.cnsStart:
      case DiveField.cnsEnd:
        if (value is double) {
          return '${value.toStringAsFixed(1)}%';
        }
        return '--';

      case DiveField.isFavorite:
      case DiveField.excludedFromStats:
      case DiveField.excludedFromGasStats:
        if (value is bool) {
          return value ? 'Yes' : 'No';
        }
        return '--';

      case DiveField.scrubberDuration:
        if (value is int) {
          return '$value min';
        }
        return '--';

      case DiveField.tags:
        if (value is List) {
          return value.isEmpty ? '--' : value.join(', ');
        }
        return '--';

      case DiveField.tankCount:
        return '$value';

      case DiveField.diveNumber:
        return '#$value';

      default:
        return '$value';
    }
  }
}

/// Format a [Duration] value as a compact elapsed time ("45min", "1h 15m",
/// "6d 13h", "1y 35d"), or "--" when missing or under a minute.
String _formatDuration(dynamic value) {
  if (value is! Duration || value.inMinutes <= 0) return '--';
  return formatElapsedEnglish(value);
}

/// A range for a narrow table cell, unit attached like
/// [VisibilityNumber.formatVisibility]: "6-12m", "<1.5m", "12m+" (issue
/// #3226), each end as [n] renders it: a measured visibility's precision
/// (issue #5214), or a swell edge's (issue #5197). Symbols rather than
/// words, so the cell needs no l10n.
String _compactRange(
  MetreRange range,
  UnitFormatter units,
  String Function(double meters) n,
) {
  final unit = units.depthSymbol;
  final min = range.minM;
  final max = range.maxM;
  if (min == null) return '<${n(max!)}$unit';
  if (max == null) return '${n(min)}$unit+';
  return '${n(min)}-${n(max)}$unit';
}
