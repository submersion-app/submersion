import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_provenance.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';

/// A rig composed for planning (issue #5028): the Weight Calculator and the
/// Trim Calculator's From your gear share one, set up on either page.
///
/// The body fields are kept as the diver typed them, so each page's text
/// fields show the same text; [planRigBody] reads them in the diver's units.
class PlanRig {
  const PlanRig({
    this.gear = const [],
    this.provenance = const [],
    this.tanks = const [],
    this.water = WaterType.salt,
    this.maxDepthM = 18,
    this.bottomMinutes = 45,
    this.bodyWeightText = '',
    this.heightCmText = '',
    this.heightFeetText = '',
    this.heightInchesText = '',
    this.bodyFatText = '',
    this.bodyWeightSeeded = false,
    this.heightSeeded = false,
    this.bodyFatSeeded = false,
    this.tanksSeeded = false,
  });

  final List<EquipmentItem> gear;

  /// Where each item in [gear] came from: the assembly it was attached
  /// through and the set applied (issue #1487).
  final List<GearProvenance> provenance;
  final List<TankPresetEntity> tanks;
  final WaterType water;
  final double maxDepthM;
  final int bottomMinutes;
  final String bodyWeightText;
  final String heightCmText;
  final String heightFeetText;
  final String heightInchesText;
  final String bodyFatText;

  /// Each profile value is offered once a run, whether or not it is used,
  /// so a late arrival never overwrites what the diver typed.
  final bool bodyWeightSeeded;
  final bool heightSeeded;
  final bool bodyFatSeeded;
  final bool tanksSeeded;

  PlanRig copyWith({
    List<EquipmentItem>? gear,
    List<GearProvenance>? provenance,
    List<TankPresetEntity>? tanks,
    WaterType? water,
    double? maxDepthM,
    int? bottomMinutes,
    String? bodyWeightText,
    String? heightCmText,
    String? heightFeetText,
    String? heightInchesText,
    String? bodyFatText,
    bool? bodyWeightSeeded,
    bool? heightSeeded,
    bool? bodyFatSeeded,
    bool? tanksSeeded,
  }) => PlanRig(
    gear: gear ?? this.gear,
    provenance: provenance ?? this.provenance,
    tanks: tanks ?? this.tanks,
    water: water ?? this.water,
    maxDepthM: maxDepthM ?? this.maxDepthM,
    bottomMinutes: bottomMinutes ?? this.bottomMinutes,
    bodyWeightText: bodyWeightText ?? this.bodyWeightText,
    heightCmText: heightCmText ?? this.heightCmText,
    heightFeetText: heightFeetText ?? this.heightFeetText,
    heightInchesText: heightInchesText ?? this.heightInchesText,
    bodyFatText: bodyFatText ?? this.bodyFatText,
    bodyWeightSeeded: bodyWeightSeeded ?? this.bodyWeightSeeded,
    heightSeeded: heightSeeded ?? this.heightSeeded,
    bodyFatSeeded: bodyFatSeeded ?? this.bodyFatSeeded,
    tanksSeeded: tanksSeeded ?? this.tanksSeeded,
  );
}

/// The id of a planning rig's cylinder at [index], in the model's tank
/// inputs and in the planned dive the Trim Calculator builds (issue #5028).
String planTankId(int index) => 'plan-tank-$index';
