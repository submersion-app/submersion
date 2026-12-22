import 'dart:convert';

import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/features/planner/domain/entities/stored_series.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/pdf_templates/pdf_localization.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/data/services/plan_file_codec.dart';
import 'package:submersion/features/planner/data/services/plan_file_names.dart';
import 'package:submersion/features/planner/data/services/plan_slate_overhead.dart';
import 'package:submersion/features/planner/data/services/plan_slate_pdf_service.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_export_actions.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_issue_text.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// [plan] as a `.subplan` file. An overhead plan's generated segments are
/// built again at the rates [config] flies, as a save builds them: a plan
/// stored before the diver's rates changed carries them at the old ones,
/// and an older build reads them in place of the route (issue #5534).
PlanExportFile subplanExport(DivePlan plan, PlanEngineConfig config) => (
  bytes: utf8.encode(planToSubplanJson(planForStorage(plan, config))),
  fileName: subplanFileName(plan.name),
  mimeType: 'application/json',
);

/// [series] as a `.subplan` file, each dive's generated segments built as
/// [subplanExport] builds them.
PlanExportFile seriesExport(StoredSeries series, PlanEngineConfig config) => (
  bytes: utf8.encode(
    seriesToSubplanJson(
      series.copyWith(
        dives: [
          for (final dive in series.dives)
            dive.copyWith(plan: planForStorage(dive.plan, config)),
        ],
      ),
    ),
  ),
  fileName: subplanFileName(series.name),
  mimeType: 'application/json',
);

/// The open plan as a `.subplan` file, read from the plan as it is now.
PlanExportFile planFileExport(WidgetRef ref) {
  final config = ref.read(planEngineConfigProvider);
  return subplanExport(
    divePlanForStorage(ref.read(divePlanNotifierProvider), config),
    config,
  );
}

/// The slate's headings in the active locale. Read before the destination
/// sheet opens, since the export builds after it closes and must not reach
/// back into a context across that gap.
PlanSlateLabels planSlateLabels(AppLocalizations l10n) => PlanSlateLabels(
  gasName: (gas) => gas.localizedName(l10n),
  runtimeTable: l10n.divePlanner_label_decoSchedule,
  gasPlan: l10n.divePlanner_label_gasConsumption,
  contingencies: l10n.plannerCanvas_contingency_title,
  lostGasLabel: l10n.plannerCanvas_contingency_lostGas,
  rangeTable: l10n.plannerCanvas_range_title,
  bailout: l10n.plannerCanvas_bailout_title,
  duration: l10n.plannerCanvas_table_duration,
  depth: l10n.plannerCanvas_table_depth,
  runtime: l10n.plannerCanvas_table_runtime,
  gas: l10n.plannerCanvas_table_gas,
  turnAt: l10n.plannerCanvas_slate_turn,
  minGas: l10n.plannerCanvas_slate_minGas,
  problemSolving: l10n.plannerCanvas_slate_problemSolving,
  noTurnRule: l10n.plannerCanvas_slate_noTurnRule,
  noStartPressure: l10n.plannerCanvas_slate_noStartPressure,
  noVolume: l10n.plannerCanvas_slate_noVolume,
  base: l10n.plannerCanvas_range_base,
  notes: l10n.planAnnotation_slate_title,
  note: l10n.planAnnotation_slate_note,
  minutes: l10n.pdf_minutes,
  maxPrefix: l10n.pdf_slateMax,
  noEligibleBailoutGas: l10n.plannerCanvas_issue_noEligibleBailoutGas,
  overhead: PlanSlateOverheadLabels(
    team: l10n.plannerOverhead_team_title,
    diver: l10n.plannerOverhead_col_diver,
    start: l10n.plannerOverhead_col_start,
    turn: l10n.plannerOverhead_col_turn,
    atTurn: l10n.plannerOverhead_col_atTurn,
    worstCase: l10n.plannerOverhead_col_worstCase,
    you: l10n.plannerOverhead_team_you,
    defaultName: l10n.plannerOverhead_team_defaultName,
    sketch: l10n.plannerOverhead_sketch_title,
    entrance: l10n.plannerOverhead_sketch_entrance,
    turnMark: l10n.plannerOverhead_sketch_turn,
    assumptions: l10n.plannerOverhead_slate_assumptions,
    noRule: l10n.plannerOverhead_slate_noRule,
    turnAt: l10n.plannerOverhead_result_turnAt,
    turnEnd: l10n.plannerOverhead_result_turnEnd,
    turnNoRule: l10n.plannerOverhead_result_noRule,
    adjusted: l10n.plannerOverhead_result_adjusted,
    disclaimer: l10n.plannerOverhead_slate_disclaimer,
    warning: (issue, units) => planIssueText(l10n, issue, units),
  ),
);

/// The open plan's slate PDF, rendered from the plan as it is now. Null when
/// another plan took its place while the results landed.
Future<PlanExportFile?> planSlateExport(
  WidgetRef ref, {
  required PlanSlateLabels labels,
  required PdfLocalization localization,
}) async {
  // The diver can leave the canvas while the results land, which ends [ref].
  final container = ProviderScope.containerOf(ref.context, listen: false);
  final results = await planSlateResults(container);
  if (results == null) return null;
  final state = results.state;
  // The plan's own values, else the diver's Settings defaults (#3552).
  final resolved = container.read(resolvedPlanEngineConfigProvider);
  final bytes = await const PlanSlatePdfService().buildSlate(
    plan: divePlanFromState(state),
    outcome: results.outcome,
    localization: localization,
    deviations: results.deviations,
    lostGas: results.lostGas,
    rangeTable: results.rangeTable,
    bailout: results.bailout,
    units: UnitFormatter(container.read(settingsProvider)),
    labels: labels,
    deviationDepthDelta: resolved.deviationDepthDelta,
    deviationTimeMinutes: resolved.deviationTimeMinutes,
    gfLow: resolved.gfLow,
    gfHigh: resolved.gfHigh,
  );
  return (
    bytes: bytes,
    fileName: planSlateFileName(state.name),
    mimeType: 'application/pdf',
  );
}
