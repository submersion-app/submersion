import 'package:submersion/core/buoyancy/body_composition.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/weight_planner/data/services/plan_rig_buoyancy.dart';
import 'package:submersion/features/weight_planner/domain/plan_rig.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// A body field's number, or null when blank or unreadable, so the
/// prediction falls back to the profile. A negative is unreadable too.
double? _typed(String text) => switch (readNumber(text, allowNegative: false)) {
  NumberValue(:final value) => value,
  NumberBlank() || NumberInvalid() => null,
};

/// The rig's body fields in kilograms, centimetres and percent, read in
/// [units]; null where blank, unreadable or implausible (issue #4525).
PlanRigBody planRigBody(PlanRig rig, UnitFormatter units) {
  final weight = _typed(rig.bodyWeightText);
  final double? cm;
  if (units.heightIsMetric) {
    cm = _typed(rig.heightCmText);
  } else {
    final feet = _typed(rig.heightFeetText);
    final inches = _typed(rig.heightInchesText);
    cm = (feet == null && inches == null)
        ? null
        : units.feetInchesToCm(feet ?? 0, inches ?? 0);
  }
  final fat = _typed(rig.bodyFatText);
  return (
    weightKg: weight != null ? units.weightToKg(weight) : null,
    heightCm: cm != null && BodyComposition.isPlausibleHeight(cm) ? cm : null,
    bodyFatPercent: fat != null && BodyComposition.isPlausibleBodyFat(fat)
        ? fat
        : null,
  );
}
