import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/gas_calculators/domain/icd_calculator.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';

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
  GasMix? previousGas;
  var previousDepth = 0.0;
  var previousTime = 0;
  var hasPosition = false;
  void inspectTransition({
    required GasMix from,
    required GasMix to,
    required double depth,
    required int runtime,
  }) {
    if ((from.o2 - to.o2).abs() < 1e-6 && (from.he - to.he).abs() < 1e-6) {
      return;
    }
    final pressure = environment.pressureAtDepth(depth);
    final result = computeIcd(IcdInputs(gasA: from, gasB: to));
    final ppN2Rise = icdNitrogenRiseBar(
      IcdInputs(gasA: from, gasB: to),
      ambientPressureBar: pressure,
    );
    final transition =
        '${_gasLabel(from)} → ${_gasLabel(to)} at ${depth.toStringAsFixed(1)} m '
        '(runtime ${runtime}s)';

    if (result.severity != IcdSeverity.ok) {
      findings.add(
        PlanIssue(
          type: PlanIssueType.icdRuleOfFifths,
          severity: PlanIssueSeverity.warning,
          message:
              'ICD rule-of-fifths ${result.severity.name}: $transition; '
              'nitrogen +${result.n2IncreasePercent.toStringAsFixed(1)}%, '
              'helium −${result.heDecreasePercent.toStringAsFixed(1)}%',
          atRuntime: runtime,
          atDepth: depth,
          value: result.n2IncreasePercent,
          threshold: result.maxAllowedN2IncreasePercent,
          icdFromGas: _gasLabel(from),
          icdToGas: _gasLabel(to),
          icdSecondaryValue: result.heDecreasePercent,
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
          atRuntime: runtime,
          atDepth: depth,
          value: ppN2Rise,
          threshold: nitrogenRiseLimitBar,
          icdFromGas: _gasLabel(from),
          icdToGas: _gasLabel(to),
        ),
      );
    }
  }

  for (final row in rows) {
    for (final leg in row.foldedTravel) {
      if (leg.seconds > 0) {
        final legSource = _sourceRowForTank(leg.tankId, rows, loopRows, row);
        final legGas = legSource == null
            ? null
            : _actualGas(
                legSource,
                environment.pressureAtDepth(leg.fromDepthMeters),
                loopRows: loopRows,
              );
        if (previousGas != null && legGas != null) {
          inspectTransition(
            from: previousGas,
            to: legGas,
            depth: leg.fromDepthMeters,
            runtime: previousTime,
          );
        }
        if (legGas != null) previousGas = legGas;
        previousTime += leg.seconds;
      }
      previousDepth = leg.toDepthMeters;
      hasPosition = true;
    }
    if (row.durationSeconds > 0) {
      final rowDepth = hasPosition ? previousDepth : row.depthMeters;
      final to = _actualGas(
        row,
        environment.pressureAtDepth(rowDepth),
        loopRows: loopRows,
      );
      if (previousGas != null) {
        inspectTransition(
          from: previousGas,
          to: to,
          depth: rowDepth,
          runtime: row.startRuntimeSeconds,
        );
      }
      previousGas = to;
      previousTime = row.runtimeSeconds;
      previousDepth = rowDepth;
      hasPosition = true;
    }
  }
  return findings;
}

PlanScheduleRow? _sourceRowForTank(
  String? tankId,
  List<PlanScheduleRow> rows,
  List<PlanScheduleRow> loopRows,
  PlanScheduleRow fallback,
) =>
    [...loopRows, ...rows].where((row) => row.tankId == tankId).firstOrNull ??
    fallback;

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
