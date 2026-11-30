import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_provenance.dart';
import 'package:submersion/features/equipment/domain/services/gear_expander.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/weight_planner/domain/plan_rig.dart';

export 'package:submersion/features/weight_planner/domain/plan_rig.dart';

/// The planning rig the Weight Calculator and the Trim Calculator share
/// (issue #5028). It lives for the app's run: not auto-disposed, never
/// saved.
class PlanRigNotifier extends Notifier<PlanRig> {
  @override
  PlanRig build() => const PlanRig();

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
