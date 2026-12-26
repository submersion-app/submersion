import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_axis.dart';
import 'package:submersion/features/gas_calculators/presentation/gas_calculator_tools.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/gas_calculators_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/rmv/rmv_input_card.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/rmv/rmv_result_card.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The RMV calculator (issue #6160): the diver's breathing rate at the
/// surface, worked out from a logged dive or from entered figures.
class RmvCalculator extends ConsumerWidget {
  const RmvCalculator({super.key, this.onUseInPlan});

  /// Takes the RMV, in L/min, into the dive plan the calculator was opened
  /// from. Without it the result goes to the Consumption calculator.
  final ValueChanged<double>? onUseInPlan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(Spacing.s16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxBodyWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Spacing.s16,
            children: [
              const RmvInputCard(),
              RmvResultCard(actions: (rmv) => _actions(context, ref, rmv)),
            ],
          ),
        ),
      ),
    );
  }

  /// The reading width the other gas calculators use.
  static const double _maxBodyWidth = 700;

  List<Widget> _actions(BuildContext context, WidgetRef ref, double rmv) {
    final l10n = context.l10n;
    final useInPlan = onUseInPlan;
    if (useInPlan != null) {
      return [
        FilledButton.icon(
          onPressed: () => useInPlan(rmv),
          icon: const Icon(Icons.check),
          label: Text(l10n.gasCalculators_rmv_useInPlan),
        ),
      ];
    }
    final units = ref.watch(unitFormatterProvider);
    final value = _consumptionRmv(UnitAxis.normalRmv(units), rmv);
    return [
      if (value == null)
        Text(
          l10n.gasCalculators_rmv_aboveConsumptionRange,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onPrimaryContainer,
          ),
        )
      else
        FilledButton.icon(
          onPressed: () {
            ref.read(consumptionSacProvider.notifier).state = value;
            context.go('$kGasCalculatorsRoutePrefix/consumption');
          },
          icon: const Icon(Icons.local_gas_station),
          label: Text(
            l10n.gasCalculators_rmv_useInConsumption(units.formatRmv(value)),
          ),
        ),
    ];
  }

  /// [rmv] as the Consumption calculator's slider can hold it, in L/min:
  /// rounded up to its next step, since a rate rounded down would plan too
  /// little gas. Null above the slider's end, for the same reason.
  static double? _consumptionRmv(UnitAxis axis, double rmv) {
    final display = axis.toDisplay(rmv);
    if (display <= axis.min) return axis.toCanonical(axis.min);
    // The tolerance keeps a value that sits on a step from being pushed to
    // the next one by binary noise.
    final steps = ((display - axis.min) / axis.step - 1e-6).ceil();
    final stepped = axis.min + steps * axis.step;
    if (stepped > axis.max + 1e-6) return null;
    return axis.toCanonical(stepped);
  }
}
