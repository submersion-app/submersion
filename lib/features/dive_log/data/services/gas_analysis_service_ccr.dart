part of 'gas_analysis_service.dart';

/// A CCR dive's rows of [GasAnalysisService.calculateCylinderSac], kept beside
/// the service so the main file stays under the size limit; a part shares its
/// private helpers.
extension _CcrCylinderSac on GasAnalysisService {
  /// A CCR dive's cylinders: a loop rate for the gas lost on the loop (see
  /// [ccrDiveUse]), and ordinary SAC and RMV only for the gas lost after a
  /// bailout (issue #4082).
  List<CylinderSac> _ccrCylinderSac({
    required Dive dive,
    required List<DiveProfilePoint> profile,
    required List<GasSwitchWithTank>? gasSwitches,
    required Map<String, List<TankPressurePoint>> resolvedPressures,
    required int diveEnd,
  }) {
    final use = ccrDiveUse(
      tanks: dive.tanks,
      gasSwitches: gasSwitches,
      tankPressures: resolvedPressures,
      diveEnd: diveEnd,
      gasModel: gasModel,
    );
    final results = <CylinderSac>[];
    for (var i = 0; i < dive.tanks.length; i++) {
      final tank = dive.tanks[i];
      // A suit inflation bottle is not breathed, so it has no row (#4243).
      if (!tank.role.isBreathingGas) continue;
      final cylinder = use.cylinders[i];
      final series = resolvedPressures[tank.id];
      final (start, end) = resolvedTankPressures(tank, series);
      final volume = consumptionVolume(tank, dive.tanks);
      final windows = cylinder.bailoutWindows;
      final avgDepthOnBailout = windows.isEmpty
          ? null
          : timeWeightedMeanAcross(
              profile,
              windows: windows,
              time: (p) => p.timestamp,
              value: (p) => p.depth,
            );
      final bailoutDepth = avgDepthOnBailout ?? dive.avgDepth;
      final sacRate = _bailoutSacRate(
        cylinder: cylinder,
        tankVolume: volume,
        avgDepth: bailoutDepth,
        environment: dive.environment,
      );
      results.add(
        CylinderSac(
          tankId: tank.id,
          tankName: tank.name,
          gasMix: tank.gasMix,
          role: tank.role,
          tankVolume: volume,
          sacRate: sacRate,
          loopRate: cylinder.loopRate,
          loopBarRate: cylinder.loopBarRate,
          startPressure: start,
          endPressure: end,
          gasModel: gasModel,
          usageDuration: Duration(
            seconds: cylinder.bailoutBar > 0
                ? windows.breathedSeconds
                : use.loopSeconds,
          ),
          avgDepthDuringUse: avgDepthOnBailout,
          hasTimeSeriesData: series != null,
          order: tank.order,
          usageWindows: windows,
          // The ambient pressure [_bailoutSacRate] divided by (issue #771).
          rateAmbientBar: sacRate == null || bailoutDepth == null
              ? null
              : dive.environment.pressureAtDepth(bailoutDepth),
        ),
      );
    }
    results.sort((a, b) => a.order.compareTo(b.order));
    return results;
  }

  /// SAC for the gas [cylinder] lost after a bailout, over the time it was
  /// breathed. Null when it lost none.
  double? _bailoutSacRate({
    required CcrCylinderUse cylinder,
    required double? tankVolume,
    required double? avgDepth,
    required DiveEnvironment environment,
  }) {
    final durationMin = cylinder.bailoutWindows.breathedSeconds / 60.0;
    if (cylinder.bailoutBar <= 0 || durationMin <= 0 || avgDepth == null) {
      return null;
    }
    final ambientPressureBar = environment.pressureAtDepth(avgDepth);
    final barUsed = tankVolume != null
        ? cylinder.bailoutLiters / tankVolume
        : cylinder.bailoutBar;
    return barUsed / durationMin / ambientPressureBar;
  }
}
