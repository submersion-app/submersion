import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_provenance.dart';
import 'package:submersion/features/equipment/domain/services/gear_expander.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/weight_planner/domain/plan_rig.dart';

export 'package:submersion/features/weight_planner/domain/plan_rig.dart';

/// The planning rig the Weight Calculator and the Trim Calculator share
/// (issue #5028). It lives for the app's run: not auto-disposed, never
/// saved.
class PlanRigNotifier extends Notifier<PlanRig> {
  @override
  PlanRig build() {
    // Each diver plans their own rig: another diver starts a fresh one,
    // with their own profile offered again.
    ref.watch(currentDiverIdProvider);
    // The body fields hold text as typed, read in the diver's units, so a
    // unit change clears them and offers the profile again in the new one.
    ref.listen(
      settingsProvider.select((s) => s.weightUnit),
      (_, _) =>
          state = state.copyWith(bodyWeightText: '', bodyWeightSeeded: false),
    );
    ref.listen(
      settingsProvider.select((s) => s.depthUnit),
      (_, _) => state = state.copyWith(
        heightCmText: '',
        heightFeetText: '',
        heightInchesText: '',
        heightSeeded: false,
      ),
    );
    return const PlanRig();
  }

  /// The gear as expanded (assemblies into their parts), with where each
  /// item came from.
  void setGear(List<EquipmentItem> gear, List<GearProvenance> provenance) {
    state = state.copyWith(gear: [...gear], provenance: [...provenance]);
  }

  /// Removes [item] and every part attached through it.
  void removeGear(EquipmentItem item) {
    final gone = GearExpander.subtreeIds(state.provenance, item.id);
    state = state.copyWith(
      gear: [
        for (final g in state.gear)
          if (!gone.contains(g.id)) g,
      ],
      provenance: GearExpander.removeSubtree(state.provenance, item.id),
    );
  }

  /// Offers [first] as the rig's cylinder once a run, in one change, so a
  /// listener tells the seed from the diver adding one.
  void seedTanks(TankPresetEntity first) {
    if (state.tanksSeeded) return;
    state = state.copyWith(
      tanksSeeded: true,
      tanks: state.tanks.isEmpty ? [first] : null,
    );
  }

  void addTank(TankPresetEntity preset) {
    state = state.copyWith(tanks: [...state.tanks, preset]);
  }

  void removeTank(int index) {
    state = state.copyWith(tanks: [...state.tanks]..removeAt(index));
  }

  void setTank(int index, TankPresetEntity preset) {
    state = state.copyWith(tanks: [...state.tanks]..[index] = preset);
  }

  void setWater(WaterType water) {
    state = state.copyWith(water: water);
  }

  void setMaxDepth(double metres) {
    state = state.copyWith(maxDepthM: metres);
  }

  void setBottomMinutes(int minutes) {
    state = state.copyWith(bottomMinutes: minutes);
  }

  /// The body fields as typed; a null field is left as it is.
  void setBodyText({
    String? weight,
    String? heightCm,
    String? heightFeet,
    String? heightInches,
    String? bodyFat,
  }) {
    state = state.copyWith(
      bodyWeightText: weight,
      heightCmText: heightCm,
      heightFeetText: heightFeet,
      heightInchesText: heightInches,
      bodyFatText: bodyFat,
    );
  }

  /// Marks a profile value as offered; marking never clears one.
  void markSeeded({
    bool bodyWeight = false,
    bool height = false,
    bool bodyFat = false,
    bool tanks = false,
  }) {
    state = state.copyWith(
      bodyWeightSeeded: state.bodyWeightSeeded || bodyWeight,
      heightSeeded: state.heightSeeded || height,
      bodyFatSeeded: state.bodyFatSeeded || bodyFat,
      tanksSeeded: state.tanksSeeded || tanks,
    );
  }
}

final planRigNotifierProvider = NotifierProvider<PlanRigNotifier, PlanRig>(
  PlanRigNotifier.new,
);
