import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/data/services/buoyancy_twin_assembler.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/equipment/domain/services/equipment_lead.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_set_providers.dart';
import 'package:submersion/features/trim_calculator/domain/plan_trim_source.dart';
import 'package:submersion/features/trim_calculator/domain/trim_lead_row.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/features/weight_planner/data/services/plan_rig_buoyancy.dart';
import 'package:submersion/features/weight_planner/presentation/helpers/plan_rig_body.dart';
import 'package:submersion/features/weight_planner/presentation/providers/plan_rig_provider.dart';
import 'package:submersion/features/weight_planner/presentation/providers/weight_planner_providers.dart';
import 'package:submersion/features/weight_presets/domain/entities/weight_preset.dart';
import 'package:submersion/features/weight_presets/presentation/providers/weight_preset_providers.dart';

/// What From your gear shows (issue #5028): the shared rig as a planned
/// dive, the model through it, the lead the diver's history suggests, and
/// the lead rows the try-out starts with.
class PlanTrimSource {
  const PlanTrimSource({
    required this.dive,
    required this.outcome,
    required this.suggestedKg,
    required this.seedRows,
    this.setIds = const [],
  });

  final Dive dive;
  final BuoyancyTwinOutcome outcome;
  final double suggestedKg;
  final List<TrimLeadRow> seedRows;

  /// The equipment sets [seedRows] were taken from. The page starts the
  /// lead over when these change: a source still loading for a new rig
  /// shows the old ones, so it never seeds from stale rows.
  final List<String> setIds;

  /// The lead the model weighed for the rows: the try-out moves the model's
  /// net by any change from it.
  double get seedLeadKg => seedRows.fold(0.0, (sum, r) => sum + r.kg);
}

/// From your gear's source; null while the rig has no cylinder (the page
/// then asks for one) or the diver's model is not fitted yet.
final planTrimSourceProvider = FutureProvider.autoDispose<PlanTrimSource?>((
  ref,
) async {
  final rig = ref.watch(planRigNotifierProvider);
  if (rig.tanks.isEmpty) return null;
  final units = ref.watch(unitFormatterProvider);
  final model = await ref.watch(weightCalibrationProvider.future);
  final body = planRigBody(rig, units);
  final dive = planTrimDive(rig);
  final builtInKg = EquipmentLead.totalKg(EquipmentLead.carriers(dive.gear));
  final suggestedKg = predictPlanRig(model, rig, body)?.totalKg ?? 0;

  final setIds = planRigSetIds(rig);
  var weights = const <WeightEntryDraft>[];
  if (setIds.isNotEmpty) {
    final sets = await ref.watch(equipmentSetsProvider.future);
    final presets = await ref.watch(weightPresetsProvider.future);
    weights = planSetWeights(
      setIds,
      setsById: {for (final s in sets) s.id: s},
      presetsById: {for (final p in presets) p.id: p},
    );
  }
  final seedRows = seedPlanLeadRows(
    presetEntries: weights,
    suggestedKg: suggestedKg,
    builtInKg: builtInKg,
    stepKg: trimLeadStepKg(units),
  );
  final seedKg = seedRows.fold(0.0, (sum, r) => sum + r.kg);
  // The model weighs every lead carried, rows and built-in alike, as it
  // does for a logged dive.
  final outcome = planRigOutcome(model, rig, body, leadKg: seedKg + builtInKg);
  if (outcome == null) return null;
  return PlanTrimSource(
    dive: dive,
    outcome: outcome,
    suggestedKg: suggestedKg,
    seedRows: seedRows,
    setIds: setIds,
  );
});
