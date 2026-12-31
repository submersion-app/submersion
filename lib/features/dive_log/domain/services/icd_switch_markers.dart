import 'package:submersion/core/deco/entities/profile_gas_segment.dart';
import 'package:submersion/features/dive_log/domain/entities/counterdiffusion_analysis.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart'
    show GasMix;
import 'package:submersion/features/gas_calculators/domain/icd_calculator.dart';

/// Rule-of-fifths cautions and violations at the gas switches of
/// [segments], in time order (issue #4530).
///
/// Open circuit to open circuit compares the two mixes as the ICD calculator
/// does. A bailout from the loop compares the mix the loop delivered at the
/// switch: the setpoint's share of O2 at [ambientPressureAt] the switch time,
/// the rest split as the diluent splits it. Switches onto or within the loop
/// are not checked, and a bailout whose ambient pressure is unknown is
/// skipped rather than guessed.
List<IcdSwitchMarker> icdSwitchMarkersOf(
  List<ProfileGasSegment> segments, {
  required double? Function(int timestamp) ambientPressureAt,
}) {
  final markers = <IcdSwitchMarker>[];
  for (var i = 1; i < segments.length; i++) {
    final before = segments[i - 1];
    final after = segments[i];
    if (after.setpoint != null) continue;

    final GasMix from;
    final setpoint = before.setpoint;
    if (setpoint == null) {
      from = gasMixFromInertFractions(fN2: before.fN2, fHe: before.fHe);
    } else {
      final ambient = ambientPressureAt(after.startTimestamp);
      if (ambient == null || ambient <= 0) continue;
      final loop = inspiredLoopGasMix(
        diluentN2: before.fN2,
        diluentHe: before.fHe,
        setpoint: setpoint,
        ambient: ambient,
      );
      if (loop == null) continue;
      from = loop;
    }
    final to = gasMixFromInertFractions(fN2: after.fN2, fHe: after.fHe);

    final severity = computeIcd(IcdInputs(gasA: from, gasB: to)).severity;
    if (severity == IcdSeverity.ok) continue;
    markers.add(
      IcdSwitchMarker(
        timestamp: after.startTimestamp,
        severity: severity,
        from: from,
        to: to,
      ),
    );
  }
  return List.unmodifiable(markers);
}
