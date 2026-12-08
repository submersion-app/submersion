import 'package:flutter/material.dart';

import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_number_field.dart';
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_units.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A passage's optional compass heading and current (issue #5534): the
/// heading draws the route sketch to scale (D18), the current changes the
/// exit time and the fraction (D16). Both may stay empty.
class OverheadPassageFields extends StatelessWidget {
  const OverheadPassageFields({
    super.key,
    required this.info,
    required this.units,
    required this.onChanged,
  });

  final PassageInfo info;
  final OverheadUnits units;
  final ValueChanged<PassageInfo> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final current = info.currentMetersPerMinute;
    final speed = current?.abs();
    // Positive flows towards the entrance: out of the cave.
    final out = (current ?? 1) >= 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        PlanNumberField(
          label: l10n.plannerOverhead_heading,
          value: info.headingDeg,
          hintValue: 0,
          suffixText: '°',
          decimals: 0,
          min: 0,
          max: 359,
          onChanged: (v) => onChanged(
            v == null
                ? info.copyWith(clearHeading: true)
                : info.copyWith(headingDeg: v % 360),
          ),
        ),
        PlanNumberField(
          label: l10n.plannerOverhead_current,
          value: speed == null ? null : units.speedDisplay(speed),
          hintValue: 0,
          suffixText: units.speedSymbol,
          decimals: 0,
          min: 0,
          onChanged: (v) {
            if (v == null || v == 0) {
              onChanged(info.copyWith(clearCurrent: true));
              return;
            }
            final metres = units.speedMetersPerMin(v);
            onChanged(
              info.copyWith(currentMetersPerMinute: out ? metres : -metres),
            );
          },
        ),
        if (speed != null && speed > 0)
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(
                value: true,
                label: Text(l10n.plannerOverhead_currentOut),
              ),
              ButtonSegment(
                value: false,
                label: Text(l10n.plannerOverhead_currentIn),
              ),
            ],
            selected: {out},
            onSelectionChanged: (s) => onChanged(
              info.copyWith(currentMetersPerMinute: s.single ? speed : -speed),
            ),
          ),
      ],
    );
  }
}
