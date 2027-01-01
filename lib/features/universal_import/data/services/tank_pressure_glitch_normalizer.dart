import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/profile/tank_pressure_glitches.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/services/payload_dive_rewrite.dart';

/// Replace every cylinder start or end pressure that the source took from a
/// signal dropout or a pre-valve lead-in reading of its own pressure series
/// with the first or last clean reading (issue #2441).
///
/// Applied once after parsing, like the surfacing rule, so it covers every
/// format at their common payload shape. `allTankPressures.tankIndex`
/// indexes the dive's `tanks` list by position, as `UddfEntityImporter`
/// resolves it.
///
/// Unlike the surfacing rule this is not a preference: a pressure read off a
/// transmitter that had lost its signal is wrong for every diver. A value
/// that matches a glitch reading is replaced, and so is a near-zero value
/// the series contradicts even though no reading matches it; without a
/// series, a near-zero value is cleared when the other end is a real
/// pressure (issue #2687). Any other header pressure is left alone. The
/// payload is rebuilt, never mutated.
ImportPayload replaceGlitchedTankPressures(ImportPayload payload) =>
    rewriteDives(payload, deglitchDiveTankPressures);

/// The role an imported tank map carries, as a [TankRole] or its stored
/// name; back gas when it carries none.
TankRole _roleOf(Object? role) => switch (role) {
  final TankRole r => r,
  final String name => TankRole.fromName(name),
  _ => TankRole.backGas,
};

/// [replaceGlitchedTankPressures] for one dive map.
Map<String, dynamic> deglitchDiveTankPressures(Map<String, dynamic> dive) {
  final tanks = dive['tanks'];
  if (tanks is! List || tanks.isEmpty) {
    return dive;
  }
  final profile = dive['profile'];
  final readingsByTank = profile is List
      ? tankReadingsByPosition(profile)
      : const <int, List<PressureReading>>{};

  var changed = false;
  final fixed = <Map<String, dynamic>>[];
  for (var i = 0; i < tanks.length; i++) {
    final tank = tanks[i];
    if (tank is! Map<String, dynamic>) {
      return dive;
    }
    final readings = readingsByTank[i] ?? const <PressureReading>[];
    final start = (tank['startPressure'] as num?)?.toDouble();
    final end = (tank['endPressure'] as num?)?.toDouble();
    final scanned = scanPressureGlitches(readings);
    // An Avelo Hydrotank's early pump-in or a purge is no lead-in or misread
    // (issue #4657): only a reading no cylinder holds is a glitch on it.
    final glitches = _roleOf(tank['role']) == TankRole.hydrotank
        ? impossibleReadingGlitchesOnly(readings, scanned)
        : scanned;
    final deglitchedStart = replaceGlitchedEndpoint(
      reportedBar: start,
      readings: readings,
      atStart: true,
      scan: glitches,
    );
    final deglitchedEnd = replaceGlitchedEndpoint(
      reportedBar: end,
      readings: readings,
      atStart: false,
      scan: glitches,
    );
    final newStart = replaceNearZeroEndpoint(
      reportedBar: deglitchedStart,
      otherBar: deglitchedEnd,
      readings: readings,
      atStart: true,
      scan: glitches,
    );
    final newEnd = replaceNearZeroEndpoint(
      reportedBar: deglitchedEnd,
      otherBar: deglitchedStart,
      readings: readings,
      atStart: false,
      scan: glitches,
    );
    if (newStart == start && newEnd == end) {
      fixed.add(tank);
      continue;
    }
    changed = true;
    fixed.add({...tank, 'startPressure': newStart, 'endPressure': newEnd});
  }

  return changed ? {...dive, 'tanks': fixed} : dive;
}

/// Each cylinder's timed readings from the payload profile, in time order,
/// keyed by position in the dive's `tanks` list. Untimed points are skipped:
/// they cannot be placed in the series.
Map<int, List<PressureReading>> tankReadingsByPosition(List<dynamic> profile) {
  final byTank = <int, List<PressureReading>>{};
  for (final raw in profile) {
    if (raw is! Map<String, dynamic>) continue;
    final t = (raw['timestamp'] as num?)?.toInt();
    if (t == null) continue;
    final all = raw['allTankPressures'];
    if (all is! List) continue;
    for (final entry in all) {
      if (entry is! Map<String, dynamic>) continue;
      final index = (entry['tankIndex'] as num?)?.toInt();
      final pressure = (entry['pressure'] as num?)?.toDouble();
      if (index != null && pressure != null && pressure.isFinite) {
        (byTank[index] ??= []).add((t: t, bar: pressure));
      }
    }
  }
  return {
    for (final entry in byTank.entries)
      entry.key: readingsInTimeOrder(entry.value),
  };
}
