import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/gas_calculators/domain/icd_calculator.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';

/// Finds existing rule-of-fifths advisories in the open-circuit portion of a
/// CCR bailout schedule.
///
/// The first bailout row is compared with the inspired loop mix at the
/// failure point. Later rows are ordinary open-circuit gas transitions. This
/// deliberately contains no nitrogen-rise threshold or other new heuristic;
/// it only extends the existing ICD calculator to bailout output.
List<PlanIssue> bailoutIcdRuleOfFifthsAdvisories({
  required List<PlanScheduleRow> loopRows,
  required List<PlanScheduleRow> bailoutRows,
  required DiveEnvironment environment,
}) {
  if (loopRows.isEmpty || bailoutRows.isEmpty) return const [];

  final findings = <PlanIssue>[];
  final loop = loopRows.last;
  PlanScheduleRow before = loop;
  for (final row in bailoutRows) {
    if (row.durationSeconds <= 0) continue;
    // Travel rows display their arrival depth but breathe the gas selected at
    // their deeper/start depth. Stop and level rows switch at their displayed
    // depth. The first bailout travel row therefore switches at the loop row's
    // depth, not at the first stop it reaches.
    final transitionDepth = row.kind == PlanScheduleRowKind.ascent
        ? before.depthMeters
        : row.depthMeters;
    final pressure = environment.pressureAtDepth(transitionDepth);
    final from = identical(before, loop)
        ? _inspiredLoopGas(before, pressure)
        : _breathedGas(before);
    final to = _breathedGas(row);
    final result = computeIcd(IcdInputs(gasA: from, gasB: to));

    if (result.severity != IcdSeverity.ok) {
      final transition =
          '${_gasLabel(from)} → ${_gasLabel(to)} at '
          '${transitionDepth.toStringAsFixed(1)} m '
          '(runtime ${row.startRuntimeSeconds}s)';
      findings.add(
        PlanIssue(
          type: PlanIssueType.icdRuleOfFifths,
          severity: PlanIssueSeverity.warning,
          message:
              'ICD rule-of-fifths ${result.severity.name}: $transition; '
              'nitrogen +${result.n2IncreasePercent.toStringAsFixed(1)}%, '
              'helium −${result.heDecreasePercent.toStringAsFixed(1)}%',
          atRuntime: row.startRuntimeSeconds,
          atDepth: transitionDepth,
          gasMix: to,
          fromGasMix: from,
          icdHeliumDecreasePercent: result.heDecreasePercent,
          value: result.n2IncreasePercent,
          threshold: result.maxAllowedN2IncreasePercent,
        ),
      );
    }
    before = row;
  }
  return findings;
}

GasMix _breathedGas(PlanScheduleRow row) =>
    gasMixFromInertFractions(fN2: 1 - row.gasFO2 - row.gasFHe, fHe: row.gasFHe);

GasMix _inspiredLoopGas(PlanScheduleRow row, double ambient) {
  if (row.ppO2 <= 0) return _breathedGas(row);
  return inspiredLoopGasMix(
        diluentN2: 1 - row.gasFO2 - row.gasFHe,
        diluentHe: row.gasFHe,
        setpoint: row.ppO2,
        ambient: ambient,
      ) ??
      _breathedGas(row);
}

String _gasLabel(GasMix gas) =>
    '${gas.o2.toStringAsFixed(0)}/${gas.he.toStringAsFixed(0)}';
