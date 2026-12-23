import 'package:flutter/material.dart';

import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The sentence for a reading outside its limits (issue #6075). [probe] is the
/// step with the typed reading applied.
///
/// A step's limits are in its own unit, but a cell linearity step's are a
/// percentage, so that one reports the result and not the millivolts.
String outOfRangeMessage(AppLocalizations l10n, PreDiveSessionItem probe) {
  final percent = probe.linearityPercent;
  final String label;
  final String value;
  final String Function(double) limit;
  if (probe.isCellLinearity && percent != null) {
    label = l10n.preDive_outOfRange_linearityLabel;
    value = l10n.preDive_outOfRange_percent(
      _percentOutside(percent, probe.valueMin, probe.valueMax),
    );
    limit = (n) => l10n.preDive_outOfRange_percent(_number(n));
  } else {
    final unit = probe.valueUnit?.trim() ?? '';
    String withUnit(double n) => '${_number(n)}${unit.isEmpty ? '' : ' $unit'}';
    label = probe.valueLabel ?? probe.title;
    value = probe.valueNumber == null ? '' : withUnit(probe.valueNumber!);
    limit = withUnit;
  }
  return switch ((probe.valueMin, probe.valueMax)) {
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

/// Makes the diver decide about a reading outside its range. True for "Keep
/// and flag"; false for "Fix it" or a dismissal, which goes back to the entry.
Future<bool> showOutOfRangeDialog(
  BuildContext context, {
  required PreDiveSessionItem probe,
}) async {
  final keep = await showDialog<bool>(
    context: context,
    builder: (context) {
      final l10n = context.l10n;
      return AlertDialog(
        scrollable: true,
        icon: Icon(
          Icons.warning_amber_rounded,
          color: Theme.of(context).colorScheme.error,
        ),
        title: Text(l10n.preDive_outOfRange_title),
        content: Text(outOfRangeMessage(l10n, probe)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.preDive_outOfRange_keep),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.preDive_outOfRange_fix),
          ),
        ],
      );
    },
  );
  return keep ?? false;
}
