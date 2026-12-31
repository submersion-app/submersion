import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The sentence for a reading outside its limits (issue #6075). [probe] is the
/// step with the typed reading applied.
///
/// A step's limits are in its own unit, but a cell linearity step's are a
/// percentage, so that one reports the result and not the millivolts.
String outOfRangeMessage(AppLocalizations l10n, PreDiveSessionItem probe) {
  final percent = probe.linearityPercent;
  final limits = probe.valueLimits;
  final String label;
  final String value;
  final String Function(double) limit;
  if (probe.isCellLinearity && percent != null) {
    label = l10n.preDive_outOfRange_linearityLabel;
    value = l10n.preDive_outOfRange_percent(
      _percentOutside(percent, limits.min, limits.max),
    );
    limit = (n) => l10n.preDive_outOfRange_percent(_number(n));
  } else {
    final unit = probe.valueUnit?.trim() ?? '';
    String withUnit(double n) => '${_number(n)}${unit.isEmpty ? '' : ' $unit'}';
    label = probe.valueLabel ?? probe.title;
    value = probe.valueNumber == null ? '' : withUnit(probe.valueNumber!);
    limit = withUnit;
  }
  return switch ((limits.min, limits.max)) {
    (final min?, final max?) => l10n.preDive_outOfRange_between(
      label,
      value,
      limit(min),
      limit(max),
    ),
    (final min?, null) => l10n.preDive_outOfRange_atLeast(
      label,
      value,
      limit(min),
    ),
    (_, final max) => l10n.preDive_outOfRange_atMost(
      label,
      value,
      max == null ? '' : limit(max),
    ),
  };
}

/// The range a reading is expected in, for a step not yet taken, or null when
/// it has no limits. The unit is named once: "Expected 8.5 to 13 mV".
String? expectedRangeLine(AppLocalizations l10n, PreDiveSessionItem item) {
  final unit = item.valueUnit?.trim() ?? '';
  String withUnit(double n) {
    if (item.isCellLinearity) {
      return l10n.preDive_outOfRange_percent(_number(n));
    }
    return unit.isEmpty ? _number(n) : '${_number(n)} $unit';
  }

  final (:min, :max) = item.valueLimits;
  if (min != null && max != null) {
    return l10n.preDive_runner_expectedBetween(_number(min), withUnit(max));
  }
  if (min != null) return l10n.preDive_runner_expectedAtLeast(withUnit(min));
  if (max != null) return l10n.preDive_runner_expectedAtMost(withUnit(max));
  return null;
}

/// [n] without the ".0" a whole number would otherwise carry.
String _number(double n) => n == n.roundToDouble()
    ? formatFixedForDisplay(n, 0)
    : formatDecimalForDisplay(n);

/// [percent] as a whole number, or with one decimal rounded away from the
/// limit it breaks when the whole number would read as inside it: "95%,
/// expected at least 95%" explains nothing.
String _percentOutside(double percent, double? min, double? max) {
  final rounded = percent.roundToDouble();
  if (min != null && percent < min && rounded >= min) {
    return _number((percent * 10).floorToDouble() / 10);
  }
  if (max != null && percent > max && rounded <= max) {
    return _number((percent * 10).ceilToDouble() / 10);
  }
  return _number(rounded);
}
