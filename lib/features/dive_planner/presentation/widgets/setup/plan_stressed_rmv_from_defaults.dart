import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The stressed RMV of a plan that has none of its own: bottom RMV times the
/// diver's factor, worked out, with a way to the factor in Settings.
///
/// Read-only on purpose. The factor is one setting for every plan, so editing
/// it from inside a plan would change the gas of all the others. A plan that
/// needs another rate gets its own stressed RMV instead.
class PlanStressedRmvFromDefaults extends StatelessWidget {
  const PlanStressedRmvFromDefaults({
    super.key,
    required this.bottomRmv,
    required this.factor,
    required this.units,
  });

  /// In L/min, as the plan keeps it.
  final double bottomRmv;

  final double factor;
  final UnitFormatter units;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Left to right in every language, or the sum reads backwards.
        Text(
          '${units.formatRmv(bottomRmv)} × ${formatDecimalForInput(factor)} = '
          '${units.formatRmv(bottomRmv * factor)}',
          textDirection: TextDirection.ltr,
          style: theme.textTheme.bodyMedium,
        ),
        TextButton.icon(
          icon: const Icon(Icons.settings_outlined, size: 18),
          label: Text(
            context.l10n.divePlanner_gasOptions_stressedChangeDefault,
          ),
          onPressed: () => context.push('/settings/safety/planner-defaults'),
        ),
      ],
    );
  }
}
