import 'package:submersion/core/utils/number_utils.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// The bottom time a parsed dive map states, as a first import and a re-sync
/// both seed it, or null to leave the profile to derive one.
///
/// A `bottomTime` is a bottom time the file states as one (Submersion's own
/// UDDF, issue #4181), kept even when it equals the runtime. Otherwise
/// `duration` is ambiguous across formats: some parsers (FIT) put a genuine
/// bottom time there, while others (Subsurface) put the runtime, so it counts
/// only when it differs from the runtime.
Duration? statedBottomTime(Map<String, dynamic> diveData) {
  final stated = diveData['bottomTime'];
  if (stated is Duration) return stated;
  final duration = diveData['duration'];
  final runtime = diveData['runtime'];
  return duration is Duration && runtime is Duration && duration != runtime
      ? duration
      : null;
}

/// One parsed profile sample as a [DiveProfilePoint], moved [offsetSeconds]
/// along the dive's timeline (a further computer whose clock started later).
///
/// Includes setpoint and ppO2 sensor readings, and each cell's millivolts:
/// UDDF has no field for them, so they arrive from Submersion's own UDDF
/// (issue #4178) and the libdivecomputer path that shares this map (#810).
DiveProfilePoint profilePointFromImport(
  Map<String, dynamic> p, {
  int offsetSeconds = 0,
}) => DiveProfilePoint(
  timestamp: (p['timestamp'] as int? ?? 0) + offsetSeconds,
  depth: asDoubleOrNull(p['depth']) ?? 0.0,
  temperature: asDoubleOrNull(p['temperature']),
  heartRate: p['heartRate'] as int?,
  cns: asDoubleOrNull(p['cns']),
  ndl: p['ndl'] as int?,
  tts: p['tts'] as int?,
  ceiling: asDoubleOrNull(p['ceiling']),
  rbt: p['rbt'] as int?,
  decoType: p['decoType'] as int?,
  setpoint: asDoubleOrNull(p['setpoint']),
  ppO2: asDoubleOrNull(p['ppO2']),
  o2Sensor1: asDoubleOrNull(p['o2Sensor1']),
  o2Sensor2: asDoubleOrNull(p['o2Sensor2']),
  o2Sensor3: asDoubleOrNull(p['o2Sensor3']),
  o2Sensor4: asDoubleOrNull(p['o2Sensor4']),
  o2Sensor5: asDoubleOrNull(p['o2Sensor5']),
  o2Sensor6: asDoubleOrNull(p['o2Sensor6']),
  // Computer-reported tissue loading, whole percents. Parsers that have
  // them (FIT n2_load, Shearwater/UDDF GF99) set these keys; the rest leave
  // them absent.
  gf99: p['gf99'] as int?,
  n2Load: p['n2Load'] as int?,
  o2SensorMv1: p['o2SensorMv1'] as int?,
  o2SensorMv2: p['o2SensorMv2'] as int?,
  o2SensorMv3: p['o2SensorMv3'] as int?,
  o2SensorMv4: p['o2SensorMv4'] as int?,
  o2SensorMv5: p['o2SensorMv5'] as int?,
  o2SensorMv6: p['o2SensorMv6'] as int?,
  // Shearwater Avelo mode (issue #4664), from the libdivecomputer path and
  // Submersion's own UDDF.
  aveloBuoyancy: asDoubleOrNull(p['aveloBuoyancy']),
  aveloGasRemaining: p['aveloGasRemaining'] as int?,
  computerRmv: asDoubleOrNull(p['computerRmv']),
  trim: asDoubleOrNull(p['trim']),
);

/// The per-tank pressure readings in parsed profile samples, keyed by the id
/// in [tankIds] (the dive's tanks by file cylinder) each `tankIndex` names,
/// and moved [offsetSeconds] along the dive's timeline. Readings for a tank
/// index the dive does not have, or whose entry is null, are dropped.
Map<String, List<({int timestamp, double pressure})>> tankPressuresFromImport(
  List<Map<String, dynamic>> profileData,
  List<String?> tankIds, {
  int offsetSeconds = 0,
}) {
  final pressuresByTank = <String, List<({int timestamp, double pressure})>>{};
  for (final p in profileData) {
    final timestamp = (p['timestamp'] as int? ?? 0) + offsetSeconds;
    final allTankPressures =
        p['allTankPressures'] as List<Map<String, dynamic>>?;
    if (allTankPressures == null) continue;
    for (final tp in allTankPressures) {
      final pressure = tp['pressure'] as double?;
      final tankIdx = tp['tankIndex'] as int? ?? 0;
      final tankId = tankIdx >= 0 && tankIdx < tankIds.length
          ? tankIds[tankIdx]
          : null;
      if (pressure != null && tankId != null) {
        pressuresByTank.putIfAbsent(tankId, () => []).add((
          timestamp: timestamp,
          pressure: pressure,
        ));
      }
    }
  }
  return pressuresByTank;
}
