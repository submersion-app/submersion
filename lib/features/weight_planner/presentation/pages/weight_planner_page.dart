import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/features/dive_log/data/services/buoyancy_twin_assembler.dart';
import 'package:submersion/core/buoyancy/placement_predictor.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_tool_pane.dart';
import 'package:submersion/features/weight_planner/data/services/plan_rig_buoyancy.dart';
import 'package:submersion/features/weight_planner/presentation/helpers/plan_rig_body.dart';
import 'package:submersion/features/weight_planner/presentation/providers/plan_rig_provider.dart';
import 'package:submersion/features/weight_planner/presentation/providers/weight_planner_providers.dart';
import 'package:submersion/features/weight_planner/presentation/widgets/plan_rig_editor.dart';
import 'package:submersion/features/weight_planner/presentation/widgets/weight_prediction_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/twin_summary_rows.dart';

export 'package:submersion/features/weight_planner/data/services/plan_rig_buoyancy.dart'
    show squareDiveProfile;

/// The Weight Planner tool: compose a rig, get a personalized weight
/// prediction from the diver's history, and swap gear to see the change.
///
/// The rig is the shared planning rig (issue #5028): the Trim Calculator's
/// From your gear edits the same one.
class WeightPlannerPage extends ConsumerStatefulWidget {
  /// Renders without its own Scaffold and AppBar, for the Planning detail
  /// pane. See [PlanningToolPane].
  final bool embedded;

  const WeightPlannerPage({super.key, this.embedded = false});

  @override
  ConsumerState<WeightPlannerPage> createState() => _WeightPlannerPageState();
}

class _WeightPlannerPageState extends ConsumerState<WeightPlannerPage> {
  String? _deltaText;
  Timer? _deltaTimer;

  @override
  void dispose() {
    _deltaTimer?.cancel();
    super.dispose();
  }

  /// Shows the prediction's change when the gear, cylinders or water
  /// change; typing in a body field shows none, as before the rig was
  /// shared.
  void _onRigChanged(PlanRig? before, PlanRig after, UnitFormatter units) {
    if (before == null) return;
    // The editor's first cylinder is a seed, not the diver's change.
    if (!before.tanksSeeded && after.tanksSeeded) return;
    final rigChanged =
        !identical(before.gear, after.gear) ||
        !identical(before.tanks, after.tanks) ||
        before.water != after.water;
    if (!rigChanged) return;
    final model = ref.read(weightCalibrationProvider).valueOrNull;
    final was = predictPlanRig(model, before, planRigBody(before, units));
    final now = predictPlanRig(model, after, planRigBody(after, units));
    if (was == null || now == null) return;
    final delta = now.totalKg - was.totalKg;
    if (delta.abs() <= 0.005) return;
    _deltaTimer?.cancel();
    setState(() {
      _deltaText = '${delta >= 0 ? '+' : ''}${units.formatWeight(delta)}';
    });
    _deltaTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _deltaText = null);
    });
  }

  static String? _exposureItemId(PlanRig rig) {
    for (final item in rig.gear) {
      if (item.type == EquipmentType.wetsuit ||
          item.type == EquipmentType.drysuit) {
        return item.id;
      }
    }
    return null;
  }

  Widget _throughDivePanel(
    BuildContext context,
    UnitFormatter units,
    BuoyancyTwinOutcome outcome,
  ) {
    final theme = Theme.of(context);
    final net = outcome.outputs.verdict.netKg;
    final String verdict;
    if (net.abs() <= 0.5) {
      verdict = context.l10n.buoyancy_verdictNeutral;
    } else if (net > 0) {
      verdict = context.l10n.buoyancy_verdictBuoyant(
        units.formatDepth(outcome.outputs.verdict.anchor.depthM),
        units.formatWeight(net.abs()),
      );
    } else {
      verdict = context.l10n.buoyancy_verdictHeavy(
        units.formatDepth(outcome.outputs.verdict.anchor.depthM),
        units.formatWeight(net.abs()),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l10n.buoyancy_throughDive,
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            const PlanRigProfileSliders(),
            const SizedBox(height: 8),
            Text(verdict, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 12),
            TwinSummaryRows(
              outputs: outcome.outputs,
              units: units,
              wingLiftCapacityKg: outcome.wingLiftCapacityKg,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final units = ref.watch(unitFormatterProvider);
    final rig = ref.watch(planRigNotifierProvider);
    ref.listen(
      planRigNotifierProvider,
      (before, after) => _onRigChanged(before, after, units),
    );
    final body = planRigBody(rig, units);
    final model = ref.watch(weightCalibrationProvider).valueOrNull;
    final prediction = predictPlanRig(model, rig, body);
    final observations =
        ref.watch(weightObservationsProvider).valueOrNull ?? const [];
    final placement = prediction != null
        ? PlacementPredictor.predict(
            totalKg: prediction.totalKg,
            observations: observations,
            exposureItemId: _exposureItemId(rig),
            incrementKg: units.settings.weightUnit == WeightUnit.kilograms
                ? 0.5
                : 0.45359237,
          )
        : null;
    // Placement (belt/integrated vs fixed) computed before the twin so its
    // droppable-lead figure can distinguish ditchable from fixed weight.
    final lead = prediction?.totalKg ?? 0.0;
    final buoyancy = model == null || lead <= 0
        ? null
        : planRigOutcome(model, rig, body, leadKg: lead, placement: placement);

    final content = SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (prediction != null)
            WeightPredictionCard(
              prediction: prediction,
              placement: placement,
              units: units,
              deltaText: _deltaText,
            )
          else
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
          const SizedBox(height: 8),
          const PlanRigEditor(),
          if (buoyancy != null) ...[
            const SizedBox(height: 16),
            _throughDivePanel(context, units, buoyancy),
          ],
          const SizedBox(height: 16),
          Card(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                context.l10n.tools_weight_disclaimer,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (widget.embedded) {
      return PlanningToolPane(
        title: context.l10n.tools_weight_title,
        child: content,
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.tools_weight_title)),
      body: content,
    );
  }
}
