import 'package:flutter/material.dart';

import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/plan_tissue_profile.dart';
import 'package:submersion/features/planner/presentation/providers/plan_background_results.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_kit.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_result_status.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_tissue_readout.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Tissue Loading in Results: the tissues of the dive on screen, which is the
/// previewed contingency while there is one, and its bailout while the chart
/// draws that. The chart's cursor reads the plan underneath a contingency, so
/// the readout names the contingency it follows.
class PlanTissueSection extends ConsumerWidget {
  const PlanTissueSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Match the chart's actual picture, including fallback for a gas gap.
    final base = ref.watch(planChartBailoutProvider);
    final preview = ref.watch(planChartBailoutPreviewProvider);
    final bailout = base.picture != null;
    final previewed = bailout && preview.picture != null;
    final profile = bailout
        ? (preview.picture ?? base.picture)?.tissueProfile
        : ref.watch(activePlanOutcomeProvider.select((o) => o.tissueProfile));
    if (profile == null) return const SizedBox.shrink();

    // A failed preview has nothing on its way: the plan's bailout stands in
    // for it, and is current.
    final pending =
        (previewed ? preview : base).status ??
        (preview.status == PlanResultStatus.failed ? null : preview.status);
    final contingency = _contingencyLabel(context, ref, previewed: previewed);
    final planId = ref.watch(divePlanNotifierProvider.select((s) => s.id));
    return Padding(
      key: const Key('planTissueSection'),
      padding: const EdgeInsets.only(top: Spacing.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlanSectionHeader(context.l10n.diveDetailSection_tissueLoading_name),
          PlanResultSection<PlanTissueProfile>(
            view: PlanResultView(
              value: profile,
              status: bailout && pending != null
                  ? PlanResultStatus.updating
                  : PlanResultStatus.current,
            ),
            builder: (profile) => PlanTissueReadout(
              // Another dive starts at its own bottom time.
              key: ValueKey((planId, bailout, contingency)),
              profile: profile,
              bailout: bailout,
              contingency: contingency,
            ),
          ),
        ],
      ),
    );
  }

  /// The contingency the tissues are for, worded as its chart chips are, or
  /// null for the plan itself.
  String? _contingencyLabel(
    BuildContext context,
    WidgetRef ref, {
    required bool previewed,
  }) {
    final combined = ref.watch(selectedContingencyProvider);
    if (!previewed && combined == null) return null;
    final selection = ref.watch(contingencySelectionProvider);
    final config = ref.watch(resolvedPlanEngineConfigProvider);
    final units = ref.watch(unitFormatterProvider);
    final l10n = context.l10n;
    return [
      if (selection.deeper)
        '+${units.formatDepth(config.deviationDepthDelta, decimals: 0)}',
      if (selection.longer) '+${config.deviationTimeMinutes}\u2032',
      for (final tank in combined?.lostTanks ?? const <DiveTank>[])
        l10n.plannerCanvas_contingency_lostGas(tank.gasMix.localizedName(l10n)),
    ].join(' ');
  }
}
