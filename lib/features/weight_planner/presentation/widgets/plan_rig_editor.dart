import 'package:flutter/material.dart';

import 'package:submersion/core/buoyancy/body_composition.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/divers/domain/entities/diver_weight_entry.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_weight_entry_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/gear_tree.dart';
import 'package:submersion/features/equipment/presentation/helpers/gear_expansion.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/features/weight_planner/presentation/helpers/plan_rig_body.dart';
import 'package:submersion/features/weight_planner/presentation/providers/plan_rig_provider.dart';
import 'package:submersion/features/weight_planner/presentation/providers/weight_planner_providers.dart';
import 'package:submersion/features/weight_planner/presentation/widgets/plan_rig_profile_fields.dart';
import 'package:submersion/features/weight_planner/presentation/widgets/rig_composer.dart';
import 'package:submersion/l10n/l10n_extension.dart';

export 'package:submersion/features/weight_planner/presentation/widgets/plan_rig_profile_fields.dart';
export 'package:submersion/features/weight_planner/presentation/widgets/plan_rig_profile_sliders.dart';

/// The planning rig's editor (issue #5028): the gear, cylinders, water and
/// body of [planRigNotifierProvider], and with [showProfile] its depth and
/// bottom time. The Weight Calculator and the Trim Calculator each host one,
/// so a rig set up on either page is the rig on the other.
///
/// It offers the diver's newest body weight, height and body fat, and the
/// first cylinder preset, once a run, never over what was typed.
class PlanRigEditor extends ConsumerStatefulWidget {
  const PlanRigEditor({
    super.key,
    this.showProfile = false,
    this.framed = true,
  });

  final bool showProfile;

  /// False drops the editor's own card; see [RigComposer.framed].
  final bool framed;

  @override
  ConsumerState<PlanRigEditor> createState() => _PlanRigEditorState();
}

class _PlanRigEditorState extends ConsumerState<PlanRigEditor> {
  final _weight = TextEditingController();
  final _heightCm = TextEditingController();
  final _heightFeet = TextEditingController();
  final _heightInches = TextEditingController();
  final _bodyFat = TextEditingController();

  PlanRigNotifier get _rig => ref.read(planRigNotifierProvider.notifier);

  @override
  void dispose() {
    _weight.dispose();
    _heightCm.dispose();
    _heightFeet.dispose();
    _heightInches.dispose();
    _bodyFat.dispose();
    super.dispose();
  }

  /// Shows [text] in [controller] when the shared rig holds other text: a
  /// change typed on the other page, or a seed.
  static void _sync(TextEditingController controller, String text) {
    if (controller.text != text) controller.text = text;
  }

  void _typed() => _rig.setBodyText(
    weight: _weight.text,
    heightCm: _heightCm.text,
    heightFeet: _heightFeet.text,
    heightInches: _heightInches.text,
    bodyFat: _bodyFat.text,
  );

  /// Offers the profile's values and the first cylinder once a run. Run
  /// after the frame: a provider is not changed while one is being built.
  void _seed(PlanRig rig, UnitFormatter units) {
    final latestWeight = ref.read(latestDiverWeightProvider).valueOrNull;
    final latestHeight = ref.read(latestDiverHeightProvider).valueOrNull;
    final latestBodyFat = ref.read(latestDiverBodyFatProvider).valueOrNull;
    final presets = ref.read(tankPresetsProvider).valueOrNull;
    if (!rig.bodyWeightSeeded && latestWeight != null) {
      _rig.markSeeded(bodyWeight: true);
      if (rig.bodyWeightText.isEmpty) {
        // Rounded to a tenth, then rendered by the locale formatter: a
        // toStringAsFixed seed would put a dot in the field that the parser
        // reads as a grouping separator under de, es and it.
        final shown = units.convertWeight(latestWeight.weightKg);
        _rig.setBodyText(
          weight: formatDecimalForInput((shown * 10).roundToDouble() / 10),
        );
      }
    }
    // The seed is a one-shot chance, consumed whether or not it is used:
    // the provider can resolve after the diver has started typing, and a
    // late seed must not clobber an in-progress edit.
    if (!rig.heightSeeded && latestHeight != null) {
      _rig.markSeeded(height: true);
      final empty = units.heightIsMetric
          ? rig.heightCmText.isEmpty
          : rig.heightFeetText.isEmpty && rig.heightInchesText.isEmpty;
      if (empty) {
        if (units.heightIsMetric) {
          _rig.setBodyText(heightCm: '${latestHeight.round()}');
        } else {
          final split = units.cmToFeetInches(latestHeight);
          _rig.setBodyText(
            heightFeet: '${split.feet}',
            heightInches: '${split.inches}',
          );
        }
      }
    }
    if (!rig.bodyFatSeeded && latestBodyFat != null) {
      _rig.markSeeded(bodyFat: true);
      if (rig.bodyFatText.isEmpty) {
        _rig.setBodyText(bodyFat: formatRoundedForInput(latestBodyFat, 1));
      }
    }
    if (!rig.tanksSeeded && presets != null && presets.isNotEmpty) {
      _rig.seedTanks(presets.first);
    }
  }

  /// Every add funnels here so an assembly expands into its parts the same
  /// way it does on a dive (issue #1487).
  Future<void> _addGear(List<EquipmentItem> items, {String? viaSetId}) async {
    final rig = ref.read(planRigNotifierProvider);
    final merged = [
      ...rig.gear,
      for (final item in items)
        if (!rig.gear.any((g) => g.id == item.id)) item,
    ];
    // Parts are scoped to the active diver (issue #2046); an unreadable
    // diver adds unscoped rather than failing the add.
    String? diverId;
    try {
      diverId = await ref.read(validatedCurrentDiverIdProvider.future);
    } catch (_) {
      diverId = null;
    }
    if (!mounted) return;
    final expansion = await expandGearOnPage(
      ref,
      additions: [
        for (final i in items) (equipmentId: i.id, viaSetId: viaSetId),
      ],
      existing: rig.provenance,
      existingItems: merged,
      diverId: diverId,
    );
    if (!mounted) return;
    // The rig as it is now: gear removed while the parts were looked up
    // stays removed.
    final current = ref.read(planRigNotifierProvider).gear;
    final ids = {for (final g in current) g.id};
    final kept = [
      ...current,
      for (final item in [...items, ...expansion.newItems])
        if (!ids.contains(item.id)) item,
    ];
    final keptIds = {for (final g in kept) g.id};
    _rig.setGear(kept, [
      for (final p in expansion.provenance)
        if (keptIds.contains(p.equipmentId)) p,
    ]);
  }

  Future<void> _saveBodyWeight(UnitFormatter units) async {
    final body = planRigBody(ref.read(planRigNotifierProvider), units);
    final kg = body.weightKg;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failed = context.l10n.recordEdit_saveFailed;
    try {
      final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
      if (kg == null || diverId == null || !mounted) return;
      final now = DateTime.now();
      await ref
          .read(diverWeightEntryRepositoryProvider)
          .createEntry(
            DiverWeightEntry(
              id: '',
              diverId: diverId,
              // The day alone, as the Body weight page stores it, so it
              // counts for a dive made earlier today.
              measuredAt: DateUtils.dateOnly(now),
              weightKg: kg,
              heightCm: body.heightCm,
              bodyFatPercent: body.bodyFatPercent,
              createdAt: now,
              updatedAt: now,
            ),
          );
      ref.invalidate(diverWeightEntriesProvider);
    } catch (_) {
      // The messenger was taken before the wait: the editor may be gone.
      messenger?.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final units = ref.watch(unitFormatterProvider);
    final rig = ref.watch(planRigNotifierProvider);
    final latestWeight = ref.watch(latestDiverWeightProvider).valueOrNull;
    final latestHeight = ref.watch(latestDiverHeightProvider).valueOrNull;
    final latestBodyFat = ref.watch(latestDiverBodyFatProvider).valueOrNull;
    ref.watch(tankPresetsProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _seed(ref.read(planRigNotifierProvider), units);
    });

    _sync(_weight, rig.bodyWeightText);
    _sync(_heightCm, rig.heightCmText);
    _sync(_heightFeet, rig.heightFeetText);
    _sync(_heightInches, rig.heightInchesText);
    _sync(_bodyFat, rig.bodyFatText);

    final body = planRigBody(rig, units);
    final enteredKg = body.weightKg;
    final enteredHeight = body.heightCm;
    final weightDiffers =
        enteredKg != null &&
        (latestWeight == null ||
            (enteredKg - latestWeight.weightKg).abs() > 0.05);
    // Half a centimetre absorbs the whole-inch rounding of an imperial seed.
    final heightDiffers =
        enteredHeight != null &&
        (latestHeight == null || (enteredHeight - latestHeight).abs() > 0.5);
    final enteredBodyFat = body.bodyFatPercent;
    final bodyFatDiffers =
        enteredBodyFat != null &&
        (latestBodyFat == null ||
            (enteredBodyFat - latestBodyFat).abs() > 0.05);
    // A profile entry always carries a weight, so height or body fat alone
    // cannot save.
    final showSave =
        enteredKg != null && (weightDiffers || heightDiffers || bodyFatDiffers);
    final model = ref.watch(weightCalibrationProvider).valueOrNull;
    final bodyProfile = ref.watch(diverBodyProfileProvider).valueOrNull;
    // A blank field falls back to the body fat the model was fitted with,
    // when there is one: the estimate is then not what a blank means.
    final blankMeansProfile =
        rig.bodyFatText.trim().isEmpty && model?.bodyFatPercent != null;
    final bodyFatEstimate = blankMeansProfile
        ? null
        : BodyComposition.displayEstimate(
            weightKg: enteredKg,
            heightCm: enteredHeight,
            ageYears: bodyProfile?.ageYears,
            sex: bodyProfile?.sex,
          );
    final bmi = enteredKg == null
        ? null
        : BodyComposition.bmi(weightKg: enteredKg, heightCm: enteredHeight);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        RigComposer(
          gear: rig.gear,
          partIds: GearTree.partIds(rig.provenance),
          partCounts: GearTree.partCounts(rig.provenance),
          tanks: rig.tanks,
          waterType: rig.water,
          bodyWeightController: _weight,
          heightCmController: _heightCm,
          heightFeetController: _heightFeet,
          heightInchesController: _heightInches,
          bodyFatController: _bodyFat,
          bodyFatEstimate: bodyFatEstimate,
          bmi: bmi,
          units: units,
          showSaveBodyWeight: showSave,
          onGearAdded: (item) => _addGear([item]),
          onGearSetAdded: (set, items) => _addGear(items, viaSetId: set.id),
          onGearRemoved: _rig.removeGear,
          onTankAdded: _rig.addTank,
          onTankRemoved: _rig.removeTank,
          onTankChanged: _rig.setTank,
          onWaterChanged: _rig.setWater,
          onSaveBodyWeight: () => _saveBodyWeight(units),
          onChanged: _typed,
          framed: widget.framed,
        ),
        if (widget.showProfile) const PlanRigProfileFields(),
      ],
    );
  }
}
