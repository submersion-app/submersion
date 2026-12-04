import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// Litres at 1 bar that one bar of the profile's consumption curve holds,
/// under [model]: what turns the curve, in bar of the reference cylinder,
/// into L/min.
///
/// The curve splits the cylinders' logged drops (issue #5308), so the dive's
/// own RMV over its SAC is exactly that: the litres every cylinder gave per
/// bar of the reference one, under the gas model. It is a unit, not a
/// correction; nothing here rescales the curve's shape. Without both rates,
/// the reference cylinder's volume, as before; null when that is unknown
/// too, and the curve stays in bar/min.
double? sacCurveLitersPerBar(Dive dive, GasModel model) {
  final rmv = dive.rmvFor(model);
  final sac = dive.sac;
  if (rmv != null && sac != null && sac > 0) return rmv / sac;
  return dive.sacReferenceVolume;
}
