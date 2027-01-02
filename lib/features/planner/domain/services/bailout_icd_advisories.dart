import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/constants/buhlmann_coefficients.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/gas_calculators/domain/icd_calculator.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/plan_gas_switches.dart';

/// Finds existing rule-of-fifths advisories in the open-circuit portion of a
/// CCR bailout schedule.
///
/// The first bailout row is compared with the inspired loop mix at the
/// failure point. Later rows are ordinary open-circuit gas transitions. This
/// deliberately contains no nitrogen-rise threshold or other new heuristic;
/// it only extends the existing ICD calculator to bailout output.
List<PlanIssue> bailoutIcdRuleOfFifthsAdvisories({
  required List<PlanScheduleRow> loopRows,
  List<PlanScheduleRow> bailoutRows = const [],
  required DiveEnvironment environment,
  List<PlanBreathingStretch> bailoutTravel = const [],
  List<PlanStop> bailoutStops = const [],
  double? failureDepthMeters,
}) {
  if (loopRows.isEmpty ||
      (bailoutRows.isEmpty && bailoutTravel.isEmpty && bailoutStops.isEmpty)) {
    return const [];
  }

  final eventRows = [
    ...bailoutTravel.map(
      (stretch) => _BailoutEvent(
        runtimeSeconds: stretch.startSeconds,
        depthMeters: stretch.startDepthMeters,
        fO2: stretch.fO2,
        fHe: stretch.fHe,
      ),
    ),
    ...bailoutStops.map(
      (stop) => _BailoutEvent(
        runtimeSeconds: stop.arrivalRuntimeSeconds,
        depthMeters: stop.depthMeters,
        fO2: stop.gasFO2,
        fHe: stop.gasFHe,
      ),
    ),
  ]..sort((a, b) => a.runtimeSeconds.compareTo(b.runtimeSeconds));
  final events = eventRows.isEmpty
      ? [
          for (final row in bailoutRows)
            _BailoutEvent(
              runtimeSeconds: row.startRuntimeSeconds,
              depthMeters: row.kind == PlanScheduleRowKind.ascent
                  ? loopRows.last.depthMeters
                  : row.depthMeters,
              fO2: row.gasFO2,
              fHe: row.gasFHe,
            ),
        ]
      : eventRows;
  final findings = <PlanIssue>[];
  final loop = loopRows.last;
  var from = _inspiredLoopGas(
    loop,
    environment.pressureAtDepth(failureDepthMeters ?? loop.depthMeters),
  );
  for (final event in events) {
    final transitionDepth = event.depthMeters;
    final to = _breathedGas(event);
    if (to == from) continue;
    final result = computeIcd(IcdInputs(gasA: from, gasB: to));

    if (result.severity != IcdSeverity.ok) {
      final transition =
          '${_gasLabel(from)} → ${_gasLabel(to)} at '
          '${transitionDepth.toStringAsFixed(1)} m '
          '(runtime ${event.runtimeSeconds}s)';
      findings.add(
        PlanIssue(
          type: PlanIssueType.icdRuleOfFifths,
          severity: PlanIssueSeverity.warning,
          message:
              'ICD rule-of-fifths ${result.severity.name}: $transition; '
              'nitrogen +${result.n2IncreasePercent.toStringAsFixed(1)}%, '
              'helium −${result.heDecreasePercent.toStringAsFixed(1)}%',
          atRuntime: event.runtimeSeconds,
          atDepth: transitionDepth,
          gasMix: to,
          fromGasMix: from,
          icdHeliumDecreasePercent: result.heDecreasePercent,
          isBailout: true,
          value: result.n2IncreasePercent,
          threshold: result.maxAllowedN2IncreasePercent,
        ),
      );
    }
    from = to;
  }
  return findings;
}

class _BailoutEvent {
  const _BailoutEvent({
    required this.runtimeSeconds,
    required this.depthMeters,
    required this.fO2,
    required this.fHe,
  });

  final int runtimeSeconds;
  final double depthMeters;
  final double fO2;
  final double fHe;
}

GasMix _breathedGas(_BailoutEvent event) =>
    gasMixFromInertFractions(fN2: 1 - event.fO2 - event.fHe, fHe: event.fHe);

GasMix _breathedGasFromRow(PlanScheduleRow row) =>
    gasMixFromInertFractions(fN2: 1 - row.gasFO2 - row.gasFHe, fHe: row.gasFHe);

GasMix _inspiredLoopGas(PlanScheduleRow row, double ambient) {
  // An authored OC leg can be the last row before failure on a mixed-mode
  // plan. Its recorded ppO2 is ambient × gas O2; do not reinterpret that row
  // as a CCR loop just because the plan also carries a loop schedule.
  final openCircuitPpO2 = ambient * row.gasFO2;
  if ((row.ppO2 - openCircuitPpO2).abs() < 1e-9) {
    return _breathedGasFromRow(row);
  }
  if (row.ppO2 <= 0) return _breathedGasFromRow(row);
  final alveolar = (ambient - waterVaporPressure).clamp(0.0, double.infinity);
  if (alveolar <= 0) return _breathedGasFromRow(row);
  return inspiredLoopGasMix(
        diluentN2: 1 - row.gasFO2 - row.gasFHe,
        diluentHe: row.gasFHe,
        setpoint: row.ppO2,
        ambient: alveolar,
      ) ??
      _breathedGasFromRow(row);
}

String _gasLabel(GasMix gas) =>
    '${gas.o2.toStringAsFixed(0)}/${gas.he.toStringAsFixed(0)}';
