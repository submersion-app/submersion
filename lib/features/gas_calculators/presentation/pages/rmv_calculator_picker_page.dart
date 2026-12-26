import 'package:flutter/material.dart';

import 'package:submersion/features/gas_calculators/presentation/widgets/rmv_calculator.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens the RMV calculator over the dive planner. Resolves to the RMV the
/// diver took into the plan, in L/min, or null when they went back.
Future<double?> pickRmvFromCalculator(BuildContext context) =>
    Navigator.of(context).push<double>(
      MaterialPageRoute(builder: (_) => const _RmvCalculatorPickerPage()),
    );

class _RmvCalculatorPickerPage extends StatelessWidget {
  const _RmvCalculatorPickerPage();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.l10n.gasCalculators_tab_rmv)),
    body: RmvCalculator(onUseInPlan: Navigator.of(context).pop),
  );
}
