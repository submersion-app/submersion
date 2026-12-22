import 'package:flutter/material.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Sorts tank IDs by their tank's order; IDs without a matching tank go last.
List<String> sortTankIdsByOrder(
  Iterable<String> tankIds,
  List<DiveTank>? tanks,
) {
  int orderOf(String id) {
    if (tanks == null) return 999;
    for (final tank in tanks) {
      if (tank.id == id) return tank.order;
    }
    return 999;
  }

  // Ties keep the dive's list order, the order the cylinder card and the
  // switch editor number them in, not the order the ids came in (#5500).
  int placeOf(String id) =>
      tankListIndex(tanks, id, orElse: tanks?.length ?? 0);

  final ids = tankIds.toList();
  ids.sort((a, b) {
    final byOrder = orderOf(a).compareTo(orderOf(b));
    return byOrder != 0 ? byOrder : placeOf(a).compareTo(placeOf(b));
  });
  return ids;
}

/// [tankId]'s place in [tanks], from 0: one less than the number the
/// cylinder card and the switch editor give it. [orElse] when it is not on
/// the list. Charts number a cylinder by this, never by its place among the
/// cylinders that carry pressure, so a stage without a transmitter listed
/// first, or two cylinders sharing an order, cannot renumber the rest
/// (issue #5500).
int tankListIndex(List<DiveTank>? tanks, String tankId, {required int orElse}) {
  final index = tanks?.indexWhere((t) => t.id == tankId) ?? -1;
  return index < 0 ? orElse : index;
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
