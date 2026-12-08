import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:fl_chart/fl_chart.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/services/breathing_gas_switches.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';
import 'package:submersion/features/dive_log/domain/services/profile_position.dart';
import 'package:submersion/features/dive_log/domain/services/tank_usage_range.dart';
import 'package:submersion/features/dive_log/presentation/widgets/gas_colors.dart';
import 'package:submersion/features/dive_log/presentation/widgets/gas_switch_dot_painter.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_metric_band.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_metric_line_builders.dart'
    show SeriesGetsLeadIn, WithFlatSurfaceLeadIn;

/// Build vertical markers for gas switch events on the profile.
/// [ringColor] rings each dot to punch it out of the profile line; the
/// chart passes the colour behind it.
///
/// Given the dive's [tanks], the cylinder the dive starts on gets a marker
/// at [diveStart] (the first sample) too, when no switch names the starting
/// gas: a sidemount diver otherwise sees one marker fewer than the
/// cylinders breathed (issue #5500). It is the cylinder the switch editor
/// names as the start ([startingTankOf]; [onLoop] as for it), and only a
/// dive with a switch gets one: a single-gas dive shows no markers.
///
/// A switch logged before [axisStart], where the chart's time axis begins
/// (one a computer switched on early logged before the first sample), is
/// drawn at [axisStart]: off the left edge, the starting gas would show no
/// marker at all.
List<LineChartBarData> buildGasSwitchMarkers(
  UnitFormatter units,
  List<GasSwitchWithTank>? gasSwitches,
  Map<String, bool> showTankPressure,
  double Function(int timestamp) findDepthAtTimestamp, {
  required Color ringColor,
  List<DiveTank>? tanks,
  int diveStart = 0,
  int axisStart = 0,
  bool onLoop = false,
}) {
  if (gasSwitches == null || gasSwitches.isEmpty) {
    return [];
  }

  final markers = <({int t, String tankId, Color color, double? depth})>[
    ?_startingMarker(gasSwitches, tanks, diveStart, onLoop: onLoop),
    for (final gs in gasSwitches)
      (
        t: gs.gasSwitch.timestamp,
        tankId: gs.gasSwitch.tankId,
        color: GasColors.forMixFraction(gs.o2Fraction, gs.heFraction),
        depth: gs.depth,
      ),
  ];

  // A cylinder unchecked in the options dialog hides its switch markers,
  // the same way an unchecked tank hides its pressure trace. An untouched
  // cylinder keeps its markers even when the Pressure default hides its
  // trace: markers have their own default (showGasSwitchMarkers).
  return [
    for (final m in markers)
      if (showTankPressure[m.tankId] ?? true)
        LineChartBarData(
          spots: [
            FlSpot(
              math.max(m.t, axisStart).toDouble(),
              -units.convertDepth(m.depth ?? findDepthAtTimestamp(m.t)),
            ),
          ],
          isCurved: false,
          color: Colors.transparent,
          barWidth: 0,
          dotData: FlDotData(
            show: true,
            getDotPainter: (spot, percent, bar, index) => GasSwitchDotPainter(
              gasColor: m.color,
              ringColor: GasColors.switchMarker,
              backdropColor: ringColor,
            ),
          ),
        ),
  ];
}

/// The marker for the cylinder the dive starts on, or null when a switch
/// within [startingSwitchGraceSeconds] of [diveStart] names the starting gas
/// already, or no switch names a cylinder of [tanks].
///
/// The switches are read as breathing gas calculations read them, as
/// [startingTankOf] does: a switch to a suit inflation bottle counts against
/// the breathing cylinder on its mix, and one on a mix no breathing cylinder
/// carries (argon) names no starting gas.
({int t, String tankId, Color color, double? depth})? _startingMarker(
  List<GasSwitchWithTank> gasSwitches,
  List<DiveTank>? tanks,
  int diveStart, {
  required bool onLoop,
}) {
  if (tanks == null) return null;
  final known = knownGasSwitches(
    breathingTanks(tanks),
    breathingGasSwitches(gasSwitches, tanks),
  );
  if (known.isEmpty) return null;
  if (known.any(
    (s) => s.gasSwitch.timestamp <= diveStart + startingSwitchGraceSeconds,
  )) {
    return null;
  }
  final start = startingTankOf(
    tanks: tanks,
    switches: known.map((s) => s.gasSwitch),
    diveStart: diveStart,
    onLoop: onLoop,
  );
  if (start == null) return null;
  return (
    t: diveStart,
    tankId: start.id,
    color: GasColors.forGasMix(start.gasMix),
    depth: null,
  );
}

/// Build multiple pressure lines for multi-tank visualization
List<LineChartBarData> buildMultiTankPressureLines(
  MetricBand band, {
  required bool hasMultiTankPressure,
  required Map<String, List<TankPressurePoint>>? tankPressures,
  required Map<String, bool> showTankPressure,
  required bool tankPressureVisibleByDefault,
  required Set<String>? estimatedTankIds,
  required List<DiveProfilePoint> profile,
  required List<String> Function(Iterable<String> tankIds) sortedTankIds,
  required Map<String, String?> Function() tankComputerIds,
  required bool Function(String? computerId) isComputerVisible,
  required DiveTank? Function(String tankId) getTankById,
  required Color Function(int index) getTankColor,
  required List<int>? Function(int index) getTankDashPattern,
  required WithFlatSurfaceLeadIn withFlatSurfaceLeadIn,
  required SeriesGetsLeadIn seriesGetsLeadIn,
  Color? singleTankColor,
  String? emphasizedTankId,
}) {
  if (!hasMultiTankPressure) return [];

  final tanks = tankPressures!;
  final lines = <LineChartBarData>[];

  // One scale across all tanks, for consistent scaling.
  final scale = tankPressureScale(tanks);
  if (scale == null) return [];
  final (min: minPressure, max: maxPressure) = scale;

  final sortedIds = sortedTankIds(tanks.keys);
  final computerIds = tankComputerIds();

  // Build a line for each visible tank
  for (var i = 0; i < sortedIds.length; i++) {
    final tankId = sortedIds[i];

    // Skip if tank is hidden, by the user or by the Pressure default when
    // they have not touched it (issue #1999).
    if (!(showTankPressure[tankId] ?? tankPressureVisibleByDefault)) continue;

    // Skip tanks attributed to a computer that's been toggled off.
    if (!isComputerVisible(computerIds[tankId])) continue;

    final pressurePoints = tanks[tankId]!;
    if (pressurePoints.isEmpty) continue;

    // Get tank for color
    final tank = getTankById(tankId);

    // A diver's chosen pressure colour applies on a single-tank dive only;
    // with several tanks the gas colours are what tell them apart (#3012).
    final color = sortedIds.length == 1 && singleTankColor != null
        ? singleTankColor
        : tank != null
        ? GasColors.forGasMix(tank.gasMix)
        : getTankColor(i);
    final dashPattern = getTankDashPattern(i);

    // A tank first breathed mid-dive keeps its own start: the lead-in only
    // bridges a series that begins at the dive's first sample. Built first so
    // the smoothing flag below reflects whether THIS tank got one.
    final tankSpots = pressurePoints
        .map(
          (p) => FlSpot(
            p.timestamp.toDouble(),
            -band.map(p.pressure, minPressure, maxPressure),
          ),
        )
        .toList();
    lines.add(
      LineChartBarData(
        spots: withFlatSurfaceLeadIn(tankSpots),
        // Synthesized estimates are straight (flat-drop-flat); curve
        // smoothing would round their corners. Real AI data stays curved.
        isCurved: !(estimatedTankIds?.contains(tankId) ?? false),
        curveSmoothness: 0.2,
        // The lead-in vertex is a sharp direction change; without this the
        // spline overshoots it and hooks below the curve at the left edge.
        preventCurveOverShooting: seriesGetsLeadIn(tankSpots, profile),
        color: color,
        barWidth: tankId == emphasizedTankId ? 3 : 1,
        isStrokeCapRound: true,
        dotData: const FlDotData(show: false),
        dashArray: dashPattern,
      ),
    );
  }

  return lines;
}
