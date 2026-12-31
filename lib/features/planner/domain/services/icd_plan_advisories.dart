import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/gas_calculators/domain/icd_calculator.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';

/// The planning heuristic used by the depth-aware ICD advisory (issue #6342).
/// This is deliberately not a physiological safety limit.
const double icdNitrogenRiseLimitBar = 0.5;

/// Adds advisory findings for the gas changes represented by [rows].  For a
/// CCR bailout, pass the loop rows separately in [loopRows]; the first OC row
/// is then compared with the actual loop gas at the bailout point.
List<PlanIssue> icdPlanAdvisories(
  List<PlanScheduleRow> rows, {
  required DiveEnvironment environment,
  List<PlanScheduleRow> loopRows = const [],
  bool warningsEnabled = true,
  double nitrogenRiseLimitBar = icdNitrogenRiseLimitBar,
}) {
  if (!warningsEnabled || rows.isEmpty) return const [];

  final findings = <PlanIssue>[];
  PlanScheduleRow? previous;
  for (final row in rows) {
    if (row.durationSeconds <= 0) continue;
    final before = previous;
    if (before == null) {
      previous = row;
      continue;
    }
    final changed =
        (row.gasFO2 - before.gasFO2).abs() > 1e-6 ||
        (row.gasFHe - before.gasFHe).abs() > 1e-6;
    if (!changed) {
      previous = row;
      continue;
    }

    final pressure = environment.pressureAtDepth(row.depthMeters);
    final from = _actualGas(before, pressure, loopRows: loopRows);
    final to = _actualGas(row, pressure, loopRows: loopRows);
    final result = computeIcd(IcdInputs(gasA: from, gasB: to));
    final ppN2Rise = (to.n2 - from.n2) / 100 * pressure;
    final depth = row.depthMeters.toStringAsFixed(1);
    final fromLabel = _gasLabel(from);
    final toLabel = _gasLabel(to);
    final transition =
        '$fromLabel → $toLabel at $depth m (runtime ${row.startRuntimeSeconds}s)';

    if (result.severity != IcdSeverity.ok) {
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
    if (ppN2Rise > nitrogenRiseLimitBar + 1e-9) {
      findings.add(
        PlanIssue(
          type: PlanIssueType.icdNitrogenRise,
          severity: PlanIssueSeverity.warning,
          message:
              'ICD nitrogen-rise heuristic: $transition; '
              'ΔppN₂ ${ppN2Rise.toStringAsFixed(3)} bar exceeds '
              '${nitrogenRiseLimitBar.toStringAsFixed(3)} bar',
          atRuntime: row.startRuntimeSeconds,
          atDepth: row.depthMeters,
          value: ppN2Rise,
          threshold: nitrogenRiseLimitBar,
        ),
      );
    }
    previous = row;
  }
  return findings;
}

GasMix _actualGas(
  PlanScheduleRow row,
  double ambient, {
  required List<PlanScheduleRow> loopRows,
}) {
  // A row in loopRows immediately before the first OC row represents the
  // modeled loop at bailout. Its ppO2 is the inspired value, not the raw
  // diluent fraction. Subsequent rows are ordinary OC gas changes.
  final isLoopRow = loopRows.any((candidate) => identical(candidate, row));
  if (!isLoopRow) {
    return GasMix(o2: row.gasFO2 * 100, he: row.gasFHe * 100);
  }
  // Preserve the diluent helium share of total inert gas (nitrogen + helium).
  final inert = 1.0 - row.gasFO2;
  if (inert <= 0 || row.ppO2 <= 0) {
    return GasMix(o2: row.gasFO2 * 100, he: row.gasFHe * 100);
  }
  final loopO2 = (row.ppO2 / ambient).clamp(0.0, 1.0);
  final loopInert = 1 - loopO2;
  return GasMix(o2: loopO2 * 100, he: loopInert * row.gasFHe / inert * 100);
}

String _gasLabel(GasMix gas) =>
    '${gas.o2.toStringAsFixed(0)}/${gas.he.toStringAsFixed(0)}';
