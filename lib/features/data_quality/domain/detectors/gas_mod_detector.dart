import 'package:collection/collection.dart';

import 'package:submersion/core/deco/max_operating_depth.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/domain/quality_thresholds.dart';
import 'package:submersion/features/data_quality/domain/detectors/quality_detector.dart';
import 'package:submersion/features/dive_log/domain/services/breathing_gas_switches.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';
import 'package:submersion/features/dive_log/domain/services/tank_usage_range.dart';

/// Flags recorded gas/depth combinations that contradict physics or
/// procedure: the recorded mix or the recorded switch depth is wrong.
/// OC only -- CCR/SCR loop ppO2 is setpoint-controlled, and gauge mode has
/// no trustworthy gas data.
class GasModDetector extends QualityDetector {
  const GasModDetector();

  @override
  String get id => 'gas_mod';

  /// 4: the ppO2 and hypoxic findings record `hePercent`, so their message
  /// names a trimix as such (issue #4209). Findings stored by version 3 lack
  /// it; the bump raises the rescan banner that rewrites them.
  /// 5: the time an impossible mix is breathed is not judged (issue #4714);
  /// the bump retires the ppO2 findings a mix stored 100 times too high
  /// raised.
  /// 6: the starting gas follows the cylinder role, not the sort order
  /// (issue #5607); the bump retires the ppO2 findings a deco bottle sorted
  /// first raised.
  @override
  int get version => 6;
  @override
  QualityCategory get category => QualityCategory.gas;

  @override
  List<QualityFinding> detect(DiveQualityContext ctx) {
    if (ctx.dive.diveMode != DiveMode.oc) return const [];
    // A suit inflation bottle is not breathed (issue #4243): it is never the
    // starting gas, and a switch to it counts against the breathing cylinder
    // on its mix.
    final tanks = breathingTanks(ctx.tanks);
    if (tanks.isEmpty) return const [];
    final switches = breathingRawGasSwitches(ctx.gasSwitches, ctx.tanks);
    final out = <QualityFinding>[];
    final environment = ctx.dive.environment;

    // Bars relative to the diver's own maximum ppO2: warn once the recorded
    // gas/depth passes their ceiling, critical when it is well past it. The
    // margin is the constants' own gap (0.2), so a diver on the default 1.6
    // ceiling keeps exactly the historical 1.6 / 1.8 behaviour.
    final ppO2WarnBar = ctx.ppO2MaxBar;
    final ppO2CriticalBar =
        ppO2WarnBar +
        (QualityThresholds.ppO2CriticalBar - QualityThresholds.ppO2WarnBar);
    // The dive starts on the back gas by role, or on the gas a switch at the
    // first sample names, as everywhere else in the app. A deco bottle that
    // merely sorts first is not breathed from the surface (issue #5607).
    final startingTank = startingTankOf(
      tanks: tanks,
      switches: switches,
      diveStart: ctx.primarySamples.firstOrNull?.t ?? 0,
    )!;

    domain.DiveTank? tankById(String tid) =>
        tanks.firstWhereOrNull((t) => t.id == tid);

    domain.GasMix mixAt(int t) {
      var active = startingTank;
      for (final sw in switches) {
        if (sw.timestamp <= t) {
          active = tankById(sw.tankId) ?? active;
        } else {
          break;
        }
      }
      return active.gasMix;
    }

    // Sustained ppO2 above limits.
    int? runStart;
    var peak = 0.0;
    double? depthAtPeak;
    var runMix = const domain.GasMix(o2: 0);
    var lastT = 0;
    void closePpo2Run() {
      if (runStart != null &&
          lastT - runStart! >= QualityThresholds.ppO2SustainSeconds) {
        out.add(
          make(
            ctx,
            discriminator: 'ppo2:${runStart! ~/ 60}',
            severity: peak >= ppO2CriticalBar
                ? QualitySeverity.critical
                : QualitySeverity.warning,
            params: {
              'peakPpO2': peak,
              'o2Percent': runMix.o2,
              'hePercent': runMix.he,
              'depthAtPeak': depthAtPeak,
              'startSeconds': runStart,
              'durationSeconds': lastT - runStart!,
            },
          ),
        );
      }
      runStart = null;
      peak = 0;
    }

    // A mix no gas can have, such as 3200% O2 stored by an older import,
    // reads as ppO2 far past any limit at every depth (issue #4714). The
    // time it is breathed, here and in the hypoxic pass, and a switch onto
    // it are not judged: the impossible gas mix finding names it, and the
    // rescan its repair queues judges the corrected mix. Every other gas on
    // the dive still is.
    for (final p in ctx.primarySamples) {
      final mix = mixAt(p.t);
      if (!mix.isPossible) {
        closePpo2Run();
        continue;
      }
      final ppo2 = mix.o2 / 100.0 * environment.pressureAtDepth(p.depth);
      if (ppo2 > ppO2WarnBar) {
        runStart ??= p.t;
        if (ppo2 > peak) {
          peak = ppo2;
          depthAtPeak = p.depth;
          runMix = mix;
        }
        lastT = p.t;
      } else {
        closePpo2Run();
      }
    }
    closePpo2Run();

    // Hypoxic mix breathed at the surface.
    int? hypoStart;
    var hypoLastT = 0;
    var hypoMix = const domain.GasMix(o2: 100);
    void closeHypoRun() {
      if (hypoStart != null &&
          hypoLastT - hypoStart! >= QualityThresholds.hypoxicSustainSeconds) {
        out.add(
          make(
            ctx,
            discriminator: 'hypoxic:${hypoStart! ~/ 60}',
            severity: QualitySeverity.warning,
            params: {
              'o2Percent': hypoMix.o2,
              'hePercent': hypoMix.he,
              'startSeconds': hypoStart,
              'durationSeconds': hypoLastT - hypoStart!,
            },
          ),
        );
      }
      hypoStart = null;
    }

    for (final p in ctx.primarySamples) {
      final mix = mixAt(p.t);
      if (!mix.isPossible) {
        closeHypoRun();
        continue;
      }
      if (mix.o2 / 100.0 < QualityThresholds.hypoxicFo2 &&
          p.depth < QualityThresholds.hypoxicMaxDepthMeters) {
        hypoStart ??= p.t;
        hypoMix = mix;
        hypoLastT = p.t;
      } else {
        closeHypoRun();
      }
    }
    closeHypoRun();

    // Switches recorded deeper than the target gas's MOD.
    for (final sw in switches) {
      final tank = tankById(sw.tankId);
      final d = sw.depth;
      if (tank == null || d == null || !tank.gasMix.isPossible) continue;
      final fo2 = tank.gasMix.o2 / 100.0;
      if (fo2 <= 0) continue;
      final mod = maxOperatingDepthMeters(
        fo2,
        maxPpO2: ppO2WarnBar,
        environment: environment,
      );
      if (d > mod + QualityThresholds.modToleranceMeters) {
        out.add(
          make(
            ctx,
            discriminator: 'switchmod:${sw.id}',
            severity: QualitySeverity.warning,
            params: {
              'switchDepth': d,
              'modMeters': mod,
              'o2Percent': tank.gasMix.o2,
            },
          ),
        );
      }
    }
    return out;
  }
}
