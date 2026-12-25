import 'package:flutter/material.dart';

import 'package:submersion/features/gas_calculators/presentation/gas_calculator_tools.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_settings_action.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/nitrox_fill_calculator.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/top_up_calculator.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/transfill_calculator.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/gas_blender_calculator.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/gas_calculators_summary_widget.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_tool_pane.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One calculator of the Gas blender hub, as a page or in the detail pane.
/// The counterpart of `GasCalculatorDetailPage`.
class GasBlenderDetailPage extends StatelessWidget {
  const GasBlenderDetailPage({
    super.key,
    required this.toolId,
    this.embedded = false,
  });

  /// One of [kGasBlenderIds]. Arrives from the URL, so it may be anything.
  final String toolId;

  /// Renders without its own [Scaffold] and [AppBar], for the detail pane.
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final tool = gasBlenderToolsOf(
      context,
    ).where((tool) => tool.id == toolId).firstOrNull;
    final calculator = _calculatorFor(toolId);

    // A stale or hand-edited link lands on the summary, not on an error.
    if (tool == null || calculator == null) {
      final title = context.l10n.planning_card_gasBlender_title;
      final summary = GasCalculatorsSummaryWidget(title: title);
      return embedded
          ? summary
          : Scaffold(
              appBar: AppBar(title: Text(title)),
              body: summary,
            );
    }

    // The gas model and the temperatures set there apply to every calculator.
    // The nitrox blender goes without: the rest of that page, fill gases and
    // prices, has nothing to do with it.
    final actions = [if (toolId != 'nitrox') const BlenderSettingsAction()];
    if (embedded) {
      return PlanningToolPane(
        title: tool.title,
        actions: actions,
        child: calculator,
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(tool.title), actions: actions),
      body: calculator,
    );
  }

  /// Kept in step with [kGasBlenderIds] by `gas_blender_detail_page_test.dart`.
  Widget? _calculatorFor(String id) => switch (id) {
    kTrimixBlenderId => const GasBlenderCalculator(),
    'nitrox' => const NitroxFillCalculator(),
    'top-up' => const TopUpCalculator(),
    'transfill' => const TransfillCalculator(),
    _ => null,
  };
}
