import 'package:submersion/core/profile/surfacing_pressure.dart';
import 'package:submersion/core/profile/tank_pressure_glitches.dart';
import 'package:submersion/features/universal_import/data/services/tank_pressure_glitch_normalizer.dart';

/// [dive] with each start or end pressure its source left out read from the
/// cylinder's own readings (issue #6188), as a download fills one the dive
/// computer did not report.
///
/// With [trimAtSurfacing] the end is the reading at the moment the diver
/// surfaced (issue #1092), otherwise the last one. Signal dropouts are passed
/// over at both ends. So is a reading above any fill, a transmitter's
/// no-reading value: the glitch scan keeps one the series ends on, as nothing
/// follows to show it false. An end that is still near zero is left out, since
/// it may be a lost signal or a cylinder that bled down. A pressure the source
/// did report is never changed. The map is rebuilt where anything changes,
/// never mutated.
Map<String, dynamic> fillMissingTankPressures(
  Map<String, dynamic> dive, {
  required bool trimAtSurfacing,
}) {
  final tanks = dive['tanks'];
  final profile = dive['profile'];
  if (tanks is! List || profile is! List) return dive;
  bool lacksPressure(Object? tank) =>
      tank is Map<String, dynamic> &&
      (tank['startPressure'] == null || tank['endPressure'] == null);
  if (!tanks.any(lacksPressure)) return dive;

  final readingsByTank = tankReadingsByPosition(profile);
  if (readingsByTank.isEmpty) return dive;
  final depths = [
    for (final point in profile)
      if (point is Map<String, dynamic>)
        if ((point['timestamp'], point['depth']) case (
          final num t,
          final num depth,
        ))
          (t: t.toInt(), depth: depth.toDouble()),
  ];

  var changed = false;
  final filled = <Map<String, dynamic>>[];
  for (var i = 0; i < tanks.length; i++) {
    final tank = tanks[i];
    if (tank is! Map<String, dynamic>) return dive;
    final readings = [
      for (final reading in readingsByTank[i] ?? const <PressureReading>[])
        if (reading.bar < kPressureGlitchAboveAnyFillBar) reading,
    ];
    if (readings.isEmpty || !lacksPressure(tank)) {
      filled.add(tank);
      continue;
    }
    final endpoints = trimAtSurfacing
        ? seriesEndpointsAtSurfacing(readings, depths: depths)
        : cleanSeriesEndpoints(readings);
    final start = tank['startPressure'] ?? _breathable(endpoints?.start);
    final end = tank['endPressure'] ?? _breathable(endpoints?.end);
    if (start == tank['startPressure'] && end == tank['endPressure']) {
      filled.add(tank);
      continue;
    }
    changed = true;
    filled.add({...tank, 'startPressure': start, 'endPressure': end});
  }
  return changed ? {...dive, 'tanks': filled} : dive;
}

/// [bar] unless it is near zero, where nobody breathes from a cylinder.
double? _breathable(double? bar) =>
    bar != null && bar >= kPressureGlitchNearZeroBar ? bar : null;
