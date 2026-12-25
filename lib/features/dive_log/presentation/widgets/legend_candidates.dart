import 'package:flutter/material.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_gas_order.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Sorts tank IDs in the gas order the dive's cylinders are listed in (issue
/// #5806); IDs without a matching tank go last, in the order given.
List<String> sortTankIdsByGas(Iterable<String> tankIds, List<DiveTank>? tanks) {
  final ids = tankIds.toList();
  final listed = {
    for (final tank in (tanks ?? const <DiveTank>[]).inGasOrder) tank.id,
  };
  return [
    ...listed.where(ids.contains),
    ...ids.where((id) => !listed.contains(id)),
  ];
}

const _tankFallbackColors = [
  Colors.orange,
  Colors.amber,
  Colors.green,
  Colors.cyan,
  Colors.purple,
  Colors.pink,
];

/// Color for a tank without gas mix info, cycling a fixed palette by index.
Color tankFallbackColor(int index) {
  return _tankFallbackColors[index % _tankFallbackColors.length];
}

/// Display label for the ceiling line, marked as calculated when it is drawn
/// against the computer's stops (issue #2552).
String ceilingLegendLabel(BuildContext context, {required bool calculated}) =>
    calculated
    ? context.l10n.diveLog_legend_label_ceilingCalculated
    : context.l10n.diveLog_legend_label_ceiling;
