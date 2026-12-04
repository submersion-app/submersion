import 'dart:math' as math;

import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/utils/gas_compressibility.dart';
import 'package:submersion/core/utils/time_weighted_mean.dart';
import 'package:submersion/features/dive_log/domain/entities/cylinder_sac.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/services/ccr_cylinder_use.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_drawdown.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_usage.dart';
import 'package:submersion/features/dive_log/domain/services/deco_stop_windows.dart';
import 'package:submersion/features/dive_log/domain/services/dive_gas_drawdowns.dart';
import 'package:submersion/features/dive_log/domain/services/dive_surface_breathing.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';
import 'package:submersion/features/dive_log/domain/services/tank_pressure_lookup.dart';
import 'package:submersion/features/dive_log/domain/services/tank_usage_range.dart';
import 'package:submersion/features/dive_log/domain/services/breathing_gas_switches.dart';

part 'gas_analysis_service_ccr.dart';
part 'gas_analysis_service_phases.dart';

/// Service for calculating SAC (Surface Air Consumption) metrics
/// per segment and per cylinder.
///
/// This service provides multiple segmentation methods:
/// - **Time-based**: Fixed intervals (e.g., every 5 minutes)
/// - **Gas-switch**: Segments divided by tank changes
/// - **Depth-phase**: Segments based on dive phases (descent, bottom, ascent)
class GasAnalysisService {
  /// Equation of state used to convert cylinder pressure to gas volume.
  ///
  /// Injected from `gasModelProvider` so a change to the preference rebuilds
  /// this service and invalidates every SAC readout that depends on it.
  final GasModel gasModel;

  const GasAnalysisService({this.gasModel = GasModel.real});

  /// Minimum segment duration in seconds to be considered valid
  static const int minSegmentDuration = 30;

  /// Depth threshold for safety stop detection (meters)
  static const double safetyStopMinDepth = 3.0;
  static const double safetyStopMaxDepth = 6.0;

  /// Minimum duration for safety stop in seconds
  static const int safetyStopMinDuration = 120;

  /// Calculate SAC segments using gas-switch segmentation.
  ///
  /// Segments are divided at each gas/tank switch event, with the time before
  /// the first switch on the cylinder the dive started on.
  /// Returns null if no gas switches recorded, or when no cylinder holds
  /// breathing gas (a suit inflation bottle alone, issue #4243).
  List<SacSegment>? calculateGasSwitchSegments({
    required List<DiveProfilePoint> profile,
    required List<DiveTank> tanks,
    required List<GasSwitchWithTank> gasSwitches,
    Map<String, List<TankPressurePoint>>? tankPressures,
    DiveEnvironment environment = DiveEnvironment.standard,
    bool onLoop = false,
    int? runtimeSeconds,
  }) {
    final breathing = breathingTanks(tanks);
    if (profile.isEmpty || gasSwitches.isEmpty || breathing.isEmpty) {
      return null;
    }

    final segments = <SacSegment>[];
    final diveEndTimestamp = profile.last.timestamp;

    // Sort gas switches by timestamp. A switch to a suit inflation bottle
    // counts against the breathing cylinder on its mix (issue #4243).
    final sortedSwitches = List<GasSwitchWithTank>.from(
      breathingGasSwitches(gasSwitches, tanks),
    )..sort((a, b) => a.gasSwitch.timestamp.compareTo(b.gasSwitch.timestamp));
    // Every switch may have named a bottle no breathing cylinder shares a
    // mix with, leaving none to segment at.
    if (sortedSwitches.isEmpty) return null;

    // Every stretch splits the cylinders' logged drops, so the rows add up
    // to what the Cylinders card says each cylinder gave (issue #5308).
    final drawdowns = DiveGasDrawdowns.of(
      profile: profile,
      tanks: tanks,
      gasSwitches: sortedSwitches,
      tankPressures: tankPressures,
      environment: environment,
      gasModel: gasModel,
      onLoop: onLoop,
      runtimeSeconds: runtimeSeconds,
    );

    void addStretch({
      required int startTime,
      required int until,
      required DiveTank tank,
      required String? tankName,
      required GasMix gasMix,
    }) {
      // A switch can be recorded after the last sample, and a runtime
      // shortened by hand ends the dive's gas before the profile does.
      final endTime = math.min(
        math.min(until, diveEndTimestamp),
        drawdowns.capSeconds ?? diveEndTimestamp,
      );
      if (endTime - startTime < minSegmentDuration) return;
      final segment = _segmentOf(
        drawdowns.stretch(startTime, endTime, tankId: tank.id),
        profile: profile,
        start: startTime,
        end: endTime,
        tankId: tank.id,
        tankName: tankName,
        gasMix: gasMix,
        type: SacSegmentationType.gasSwitch,
      );
      if (segment != null) segments.add(segment);
    }

    // The dive starts on a cylinder too, though only some computers log a
    // switch to it. Without this its time would be on no segment.
    final startingTank = activeTankAt(
      tanks: tanks,
      gasSwitches: sortedSwitches,
      timestamp: profile.first.timestamp,
      diveStart: profile.first.timestamp,
      onLoop: onLoop,
    );
    if (startingTank != null) {
      addStretch(
        startTime: profile.first.timestamp,
        until: sortedSwitches.first.gasSwitch.timestamp,
        tank: startingTank,
        tankName: startingTank.name,
        gasMix: startingTank.gasMix,
      );
    }

    // Create segments from gas switch boundaries
    for (int i = 0; i < sortedSwitches.length; i++) {
      final currentSwitch = sortedSwitches[i];

      // Find the tank for this segment
      final tank = tanks.firstWhere(
        (t) => t.id == currentSwitch.gasSwitch.tankId,
        orElse: () => breathing.first,
      );

      addStretch(
        startTime: currentSwitch.gasSwitch.timestamp,
        until: i + 1 < sortedSwitches.length
            ? sortedSwitches[i + 1].gasSwitch.timestamp
            : diveEndTimestamp,
        tank: tank,
        tankName: currentSwitch.tankName,
        gasMix: GasMix(
          o2: currentSwitch.o2Fraction * 100,
          he: currentSwitch.heFraction * 100,
        ),
      );
    }

    return segments.isEmpty ? null : segments;
  }

  /// Calculate SAC segments using depth-phase segmentation.
  ///
  /// Automatically detects dive phases: descent, bottom, ascent, safety stop.
  /// A hold inside one of [decoStops], or on a sample [ndlCurve] reads as in
  /// deco, is a deco stop, not a safety stop. The curve catches the short stops
  /// that are too brief to be a window. A curve whose length does not match
  /// [profile] is another series, and is treated as absent. A hold inside one
  /// of [safetyStops] stays a safety stop, so this agrees with the chart.
  List<SacSegment>? calculatePhaseSegments({
    required List<DiveProfilePoint> profile,
    required List<DiveTank> tanks,
    Map<String, List<TankPressurePoint>>? tankPressures,
    List<GasSwitchWithTank>? gasSwitches,
    DiveEnvironment environment = DiveEnvironment.standard,
    List<StopWindow> decoStops = const [],
    List<StopWindow> safetyStops = const [],
    List<int> ndlCurve = const [],
    bool onLoop = false,
    int? runtimeSeconds,
  }) {
    if (profile.length < 10) return null;
    // A switch to a suit inflation bottle counts against the breathing
    // cylinder on its mix (issue #4243), once for every segment below, so
    // the proration fallback reads the same switches the windows do.
    if (gasSwitches != null) {
      gasSwitches = breathingGasSwitches(gasSwitches, tanks);
    }

    // Find max depth
    final maxDepth = profile.map((p) => p.depth).reduce(math.max);
    if (maxDepth < 3.0) return null; // Too shallow

    final alignedNdl = ndlCurve.length == profile.length
        ? ndlCurve
        : const <int>[];

    // Classify each profile point by phase
    final phasePoints = <({int timestamp, DivePhase phase})>[];
    for (int i = 0; i < profile.length; i++) {
      final timestamp = profile[i].timestamp;
      bool isInside(StopWindow w) => timestamp >= w.start && timestamp <= w.end;
      var phase = _classifyPhase(profile, i, maxDepth);
      if (phase == DivePhase.safetyStop &&
          !safetyStops.any(isInside) &&
          (decoStops.any(isInside) || isDecoSample(profile, alignedNdl, i))) {
        phase = DivePhase.deco;
      }
      phasePoints.add((timestamp: timestamp, phase: phase));
    }

    // Group consecutive points by phase
    final rawSegments = <({int start, int end, DivePhase phase})>[];
    DivePhase? currentPhase;
    int segmentStart = profile.first.timestamp;

    for (int i = 0; i < phasePoints.length; i++) {
      final point = phasePoints[i];
      if (currentPhase == null) {
        currentPhase = point.phase;
        segmentStart = point.timestamp;
      } else if (point.phase != currentPhase) {
        rawSegments.add((
          start: segmentStart,
          end: point.timestamp,
          phase: currentPhase,
        ));
        currentPhase = point.phase;
        segmentStart = point.timestamp;
      }
    }

    // Add final segment
    if (currentPhase != null) {
      rawSegments.add((
        start: segmentStart,
        end: profile.last.timestamp,
        phase: currentPhase,
      ));
    }

    // Merge small segments (< minSegmentDuration) into adjacent ones
    final mergedSegments = _mergeSmallSegments(rawSegments);

    // Each phase takes its share of every cylinder's logged drop over its
    // underwater minutes, so the rows add up to the dive's gas used and
    // their mean is the dive's rate (issue #5308). A phase can span a gas
    // switch, so it counts every cylinder breathed in it.
    final drawdowns = DiveGasDrawdowns.of(
      profile: profile,
      tanks: tanks,
      gasSwitches: gasSwitches,
      tankPressures: tankPressures,
      environment: environment,
      gasModel: gasModel,
      onLoop: onLoop,
      runtimeSeconds: runtimeSeconds,
    );
    if (drawdowns.isEmpty) return null;
    // A runtime shortened by hand ends the dive's gas before the profile
    // does, so a phase ends there too and one after it has none.
    final cap = drawdowns.capSeconds;
    SacSegment? phaseSegment(({int start, int end, DivePhase phase}) raw) {
      final seg = cap == null || raw.end <= cap
          ? raw
          : (start: raw.start, end: cap, phase: raw.phase);
      if (seg.end <= seg.start) return null;
      // A phase on one cylinder is that cylinder's, in its own bar, as the
      // gas rows are; one that spans a switch counts them all in bar of the
      // reference.
      final breathed = drawdowns.breathedBetween(seg.start, seg.end);
      final only = breathed.length == 1 && drawdowns.isPlaced(breathed.single)
          ? tanks.firstWhere((t) => t.id == breathed.single)
          : null;
      return _segmentOf(
        drawdowns.stretch(seg.start, seg.end, tankId: only?.id),
        profile: profile,
        start: seg.start,
        end: seg.end,
        tankId: only?.id,
        tankName: only?.name,
        gasMix: only?.gasMix,
        phase: seg.phase,
        type: SacSegmentationType.depthPhase,
      );
    }

    final segments = <SacSegment>[
      for (final seg in mergedSegments) ?phaseSegment(seg),
    ];

    return segments.isEmpty ? null : segments;
  }

  /// The dive in fixed [intervalSeconds] stretches of its underwater time,
  /// each taking its share of every cylinder's logged drop (issue #5308), so
  /// the columns add up to the dive's gas used and their mean is its rate.
  /// Stretches the diver spent at the surface are left out. Null when no
  /// cylinder has pressures to split.
  List<SacSegment>? calculateTimeSegments({
    required List<DiveProfilePoint> profile,
    required List<DiveTank> tanks,
    List<GasSwitchWithTank>? gasSwitches,
    Map<String, List<TankPressurePoint>>? tankPressures,
    DiveEnvironment environment = DiveEnvironment.standard,
    bool onLoop = false,
    int? runtimeSeconds,
    int intervalSeconds = 300,
  }) {
    if (profile.length < 2 || onLoop) return null;
    final drawdowns = DiveGasDrawdowns.of(
      profile: profile,
      tanks: tanks,
      gasSwitches: gasSwitches,
      tankPressures: tankPressures,
      environment: environment,
      gasModel: gasModel,
      runtimeSeconds: runtimeSeconds,
    );
    if (drawdowns.isEmpty || drawdowns.intervals.isEmpty) return null;
    final intervals = drawdowns.intervals;
    final underwater = intervals.fold(0, (sum, i) => sum + i.end - i.start);
    if (underwater <= 0) return null;
    // The columns step through underwater time, then each edge is placed in
    // the recording, so a surface interval neither shortens a column nor
    // shifts the ones after it (PR review). An edge that falls where a
    // surface interval begins ends one column there and starts the next
    // where the diver went back down.
    int recordingSecond(int elapsed, {required bool opening}) {
      var before = 0;
      for (final i in intervals) {
        final length = i.end - i.start;
        final inside = opening
            ? elapsed < before + length
            : elapsed <= before + length;
        if (inside) return i.start + (elapsed - before);
        before += length;
      }
      return intervals.last.end;
    }

    // A stretch with too little underwater time for a steady rate (the end
    // of the dive) joins the next one, the last joins the one before, so no
    // gas falls between the columns.
    final bounds = <({int start, int end})>[];
    var from = 0;
    for (
      var edge = intervalSeconds;
      from < underwater;
      edge += intervalSeconds
    ) {
      final to = math.min(edge, underwater);
      final start = recordingSecond(from, opening: true);
      final end = recordingSecond(to, opening: false);
      final breathed = drawdowns.stretch(start, end)?.breathingSeconds ?? 0;
      if (breathed >= minSegmentDuration || to == underwater) {
        bounds.add((start: start, end: end));
        from = to;
      }
    }
    if (bounds.length > 1 &&
        (drawdowns
                    .stretch(bounds.last.start, bounds.last.end)
                    ?.breathingSeconds ??
                0) <
            minSegmentDuration) {
      final tail = bounds.removeLast();
      bounds[bounds.length - 1] = (start: bounds.last.start, end: tail.end);
    }
    final segments = <SacSegment>[
      for (final b in bounds)
        ?_segmentOf(
          drawdowns.stretch(b.start, b.end),
          profile: profile,
          start: b.start,
          end: b.end,
          type: SacSegmentationType.timeInterval,
        ),
    ];
    return segments.isEmpty ? null : segments;
  }

  /// A segment from [start] to [end] carrying [gas], or null without it.
  static SacSegment? _segmentOf(
    StretchGas? gas, {
    required List<DiveProfilePoint> profile,
    required int start,
    required int end,
    required SacSegmentationType type,
    String? tankId,
    String? tankName,
    GasMix? gasMix,
    DivePhase? phase,
  }) {
    if (gas == null) return null;
    final depths = _segmentDepths(profile, start, end);
    final minutes = gas.breathingSeconds / 60.0;
    return SacSegment(
      startTimestamp: start,
      endTimestamp: end,
      avgDepth: gas.avgDepth,
      minDepth: depths?.minDepth ?? gas.avgDepth,
      maxDepth: depths?.maxDepth ?? gas.avgDepth,
      sacRate: gas.referenceBar / minutes / gas.ambientBar,
      gasConsumed: gas.referenceBar,
      gasLiters: gas.liters,
      breathingSeconds: gas.breathingSeconds,
      ambientBar: gas.ambientBar,
      tankId: tankId,
      tankName: tankName,
      gasMix: gasMix,
      phase: phase,
      segmentationType: type,
    );
  }

  /// Calculate SAC for each cylinder independently.
  ///
  /// Works with basic tank data (start/end pressures) and provides
  /// enhanced accuracy when time-series pressure data is available.
  ///
  /// On a CCR dive every cylinder gets a row, since nothing else says when an
  /// O2 supply was used: see [_ccrCylinderSac].
  List<CylinderSac> calculateCylinderSac({
    required Dive dive,
    required List<DiveProfilePoint> profile,
    List<GasSwitchWithTank>? gasSwitches,
    Map<String, List<TankPressurePoint>>? tankPressures,
  }) {
    final results = <CylinderSac>[];
    final environment = dive.environment;
    // A switch to a suit inflation bottle counts against the breathing
    // cylinder on its mix (issue #4243).
    if (gasSwitches != null) {
      gasSwitches = breathingGasSwitches(gasSwitches, dive.tanks);
    }

    // Resolve each tank's time-series pressure, tolerating series that were
    // re-keyed under a stale tank id (see [resolveTankPressureSeries]).
    final resolvedPressures = resolveTankPressureSeries(
      dive.tanks,
      tankPressures,
    );

    final diveEnd =
        dive.measuredRuntime?.inSeconds ?? profile.lastOrNull?.timestamp ?? 0;

    if (dive.isCCR) {
      return _ccrCylinderSac(
        dive: dive,
        profile: profile,
        gasSwitches: gasSwitches,
        resolvedPressures: resolvedPressures,
        diveEnd: diveEnd,
      );
    }

    // The dive's gas-use window, stretched over surface time a switch or a
    // falling pressure says a cylinder was breathed in (issue #2930). The
    // same for every cylinder, so worked out once.
    final gasUse = diveGasUseWindow(
      profile: profile,
      tanks: dive.tanks,
      switches: [
        for (final sw in gasSwitches ?? const <GasSwitchWithTank>[])
          (tankId: sw.gasSwitch.tankId, timestamp: sw.gasSwitch.timestamp),
      ],
      tankPressures: tankPressures,
    ).window;

    for (final tank in dive.tanks) {
      // A suit inflation bottle is not breathed, so it has no SAC (#4243),
      // and an Avelo Hydrotank's pressure is no measure of the gas used
      // (#4657).
      if (!tank.role.pressureMeasuresGasUse) continue;
      // Its own size, else its matched partner's (issue #3109).
      final volume = consumptionVolume(tank, dive.tanks);
      // When, how long and how deep this tank was breathed: shared with the
      // Insights role rates so the two agree (issue #4315).
      final usage = cylinderUsage(
        tank: tank,
        tanks: dive.tanks,
        profile: profile,
        gasSwitches: gasSwitches,
        diveEnd: diveEnd,
        gasUse: gasUse,
      );
      if (usage == null) continue;
      final usageWindows = usage.windows;
      final usageSeconds = usage.seconds;
      final avgDepthDuringUse = usage.avgDepth;

      // Check if we have time-series pressure data for this tank (matched by
      // id, or adopted from a re-keyed/orphaned series).
      final tsPressures = resolvedPressures[tank.id];
      final hasTsData = tsPressures != null && tsPressures.isNotEmpty;

      // Gas used and the rate both read the cylinder's start and end
      // pressures, as the dive's own SAC and RMV do; a series fills in only
      // what was not logged (issue #5308). A series that stops part way
      // through the dive would otherwise read as a cylinder barely breathed.
      final (startBar, endBar) = resolvedTankPressures(tank, tsPressures);
      final drawdown = startBar == null || endBar == null
          ? null
          : cylinderDrawdown(
              startBar: startBar,
              endBar: endBar,
              windows: usageWindows,
              profile: profile,
              environment: environment,
              series: tsPressures,
            );

      double? sacRate;
      // The ambient pressure the rate was divided by (issue #771).
      double? rateAmbientBar;
      // Surface minutes the diver entered that the rate counts (issue #2930).
      var surfaceSeconds = 0;

      // A recorded average depth of 0 is none recorded, as the dive's own
      // rates and SQL read it (issue #5308).
      final recordedDepth = (dive.avgDepth ?? 0) > 0 ? dive.avgDepth : null;
      if (startBar != null &&
          endBar != null &&
          (avgDepthDuringUse ?? recordedDepth) != null) {
        // Fall back to the dive's average depth when there are no profile
        // samples in the usage window (older or manually-logged dives store a
        // summary avgDepth but no depth profile). Without this the ambient
        // pressure correction below could not run and SAC by cylinder would be
        // blank for every profileless dive (issue #510).
        final effectiveAvgDepth = avgDepthDuringUse ?? recordedDepth!;
        final pressureUsed = startBar - endBar;
        if (pressureUsed > 0) {
          // An end pressure read off the gauge includes gas breathed at the
          // surface after the computer stopped, so the minutes the diver
          // entered for it count here, at 0 m (issue #2930). A transmitter's
          // last reading holds none of it, as the dive's own SAC reads it.
          final entered = tank.hasPressureSeries || hasTsData
              ? 0
              : tank.surfaceBreathingDuration?.inSeconds ?? 0;
          final totalSeconds = usageSeconds + entered;
          final durationMin = totalSeconds / 60.0;
          if (durationMin > 0) {
            final ambientPressureBar = environment.pressureAtDepth(
              effectiveAvgDepth * usageSeconds / totalSeconds,
            );
            if (volume != null) {
              sacRate = _zCorrectedSacRate(
                tankVolume: volume,
                startPressureBar: startBar,
                endPressureBar: endBar,
                o2Percent: tank.gasMix.o2,
                hePercent: tank.gasMix.he,
                durationMin: durationMin,
                ambientPressureBar: ambientPressureBar,
                model: gasModel,
              );
            } else {
              // Fallback: pressure-based SAC (bar/min) when no tank volume
              sacRate = pressureUsed / durationMin / ambientPressureBar;
            }
            if (sacRate != null) {
              rateAmbientBar = ambientPressureBar;
              surfaceSeconds = entered;
            }
          }
        }
      }

      results.add(
        CylinderSac(
          tankId: tank.id,
          tankName: tank.name,
          gasMix: tank.gasMix,
          role: tank.role,
          tankVolume: volume,
          sacRate: sacRate,
          startPressure: startBar,
          endPressure: endBar,
          gasModel: gasModel,
          usageDuration: Duration(seconds: usageSeconds + surfaceSeconds),
          avgDepthDuringUse: avgDepthDuringUse,
          hasTimeSeriesData: hasTsData,
          order: tank.order,
          usageWindows: usageWindows,
          usageFromRecordedDuration: usage.fromRecordedDuration,
          rateAmbientBar: rateAmbientBar,
          surfaceSeconds: surfaceSeconds,
          seriesCoverage: hasTsData ? drawdown?.seriesCoverage : null,
        ),
      );
    }

    // Sort by tank order
    results.sort((a, b) => a.order.compareTo(b.order));
    return results;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Private Helper Methods
  // ─────────────────────────────────────────────────────────────────────────

  /// Depth over the whole of a segment, reading the profile at its edges so a
  /// stint between two samples still has one. Null when the profile does not
  /// reach the segment.
  static ({double avgDepth, double minDepth, double maxDepth})? _segmentDepths(
    List<DiveProfilePoint> profile,
    int start,
    int end,
  ) {
    final window = samplesInWindow(
      profile,
      start: start,
      end: end,
      time: (p) => p.timestamp,
      value: (p) => p.depth,
    );
    if (window.isEmpty) return null;
    final depths = window.map((s) => s.value);
    return (
      avgDepth: timeWeightedMeanOfWindow(window)!,
      minDepth: depths.reduce(math.min),
      maxDepth: depths.reduce(math.max),
    );
  }

  /// Compute SAC rate under [model], using its gas volumes.
  ///
  /// Returns the SAC rate in bar/min at surface, or null if gas used ≤ 0.
  /// gasVolume() returns liters at 1 bar, so dividing by tankVolume yields
  /// bar directly and [ambientPressureBar] is in the same reference.
  static double? _zCorrectedSacRate({
    required double tankVolume,
    required double startPressureBar,
    required double endPressureBar,
    required double o2Percent,
    required double hePercent,
    required double durationMin,
    required double ambientPressureBar,
    required GasModel model,
  }) {
    if (tankVolume <= 0 || durationMin <= 0 || ambientPressureBar <= 0) {
      return null;
    }
    final startVol = gasVolume(
      tankSizeLiters: tankVolume,
      pressureBar: startPressureBar,
      o2Percent: o2Percent,
      hePercent: hePercent,
      model: model,
    );
    final endVol = gasVolume(
      tankSizeLiters: tankVolume,
      pressureBar: endPressureBar,
      o2Percent: o2Percent,
      hePercent: hePercent,
      model: model,
    );
    final gasUsedLiters = startVol - endVol;
    if (gasUsedLiters <= 0) return null;
    return gasUsedLiters / tankVolume / durationMin / ambientPressureBar;
  }
}
