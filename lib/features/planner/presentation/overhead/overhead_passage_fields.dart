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
    required this.onEdit,
    this.headingKey,
    this.currentKey,
  });

  final PassageInfo info;
  final OverheadUnits units;

  /// Receives each change as an edit of the passage as it is when the change
  /// lands, so two fields a dialog's Save commits in one frame both count.
  final void Function(PassageInfo Function(PassageInfo info) edit) onEdit;

  /// Keys for a form that commits the fields before it saves (see
  /// [PlanNumberFieldState.commit]).
  final GlobalKey<PlanNumberFieldState>? headingKey;
  final GlobalKey<PlanNumberFieldState>? currentKey;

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
          key: headingKey,
          label: l10n.plannerOverhead_heading,
          value: info.headingDeg,
          hintValue: 0,
          suffixText: '°',
          decimals: 0,
          min: 0,
          max: 359,
          onChanged: (v) => onEdit(
            (i) => v == null
                ? i.copyWith(clearHeading: true)
                : i.copyWith(headingDeg: v % 360),
          ),
        ),
        PlanNumberField(
          key: currentKey,
          label: l10n.plannerOverhead_current,
          value: speed == null ? null : units.speedDisplay(speed),
          hintValue: 0,
          suffixText: units.speedSymbol,
          decimals: 0,
          min: 0,
          onChanged: (v) {
            if (v == null || v == 0) {
              onEdit((i) => i.copyWith(clearCurrent: true));
              return;
            }
            final metres = units.speedMetersPerMin(v);
            // Keeps the direction the passage has when the change lands.
            onEdit(
              (i) => i.copyWith(
                currentMetersPerMinute: (i.currentMetersPerMinute ?? 1) >= 0
                    ? metres
                    : -metres,
              ),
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
            onSelectionChanged: (s) => onEdit((i) {
              final now = (i.currentMetersPerMinute ?? 0).abs();
              return i.copyWith(currentMetersPerMinute: s.single ? now : -now);
            }),
          ),
      ],
    );
  }
}
