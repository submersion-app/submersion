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
    final pressure = environment.pressureAtDepth(row.depthMeters);
    final from = identical(before, loop)
        ? _inspiredLoopGas(before, pressure)
        : _breathedGas(before);
    final to = _breathedGas(row);
    final result = computeIcd(IcdInputs(gasA: from, gasB: to));

    if (result.severity != IcdSeverity.ok) {
      final transition =
          '${_gasLabel(from)} → ${_gasLabel(to)} at '
          '${row.depthMeters.toStringAsFixed(1)} m '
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
          atDepth: row.depthMeters,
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
    GasMix(o2: row.gasFO2 * 100, he: row.gasFHe * 100);

GasMix _inspiredLoopGas(PlanScheduleRow row, double ambient) {
  final inert = row.gasFO2 + row.gasFHe < 1 ? row.gasFO2 + row.gasFHe : 0.0;
  if (inert <= 0 || row.ppO2 <= 0) return _breathedGas(row);

  final loopO2 = (row.ppO2 / ambient).clamp(0.0, 1.0);
  final loopInert = 1 - loopO2;
  return GasMix(o2: loopO2 * 100, he: loopInert * row.gasFHe / inert * 100);
}

String _gasLabel(GasMix gas) =>
    '${gas.o2.toStringAsFixed(0)}/${gas.he.toStringAsFixed(0)}';
