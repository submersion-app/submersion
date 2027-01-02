import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
export '../../../../features/dive_log/data/repositories/dive_computer_repository_impl.dart'
    show EventData, TankData, GasSwitchData;

/// Service for parsing downloaded dive data into app entities.
///
/// Converts the raw data from dive computers into the format used
/// by the app's database and UI.
class DiveParser {
  const DiveParser();

  /// Convert a downloaded dive's profile samples to ProfilePointData.
  ///
  /// This is the format used by the dive_computer_repository for import.
  /// Note: timestamps are stored as seconds from dive start, not absolute time.
  List<ProfilePointData> parseProfile(DownloadedDive dive) {
    final points = <ProfilePointData>[];

    for (final sample in dive.profile) {
      points.add(
        ProfilePointData(
          // Use relative time in seconds from dive start
          // (the chart and profile analysis expect this format)
          timestamp: sample.timeSeconds,
          depth: sample.depth,
          pressure: sample.pressure,
          temperature: sample.temperature,
          heartRate: sample.heartRate,
          heading: sample.heading,
          // Preserve tank index for multi-tank pressure tracking
          tankIndex: sample.tankIndex,
          // Every transmitter's reading at this sample (issue #1223)
          tankPressures: sample.tankPressures,
          // Decompression and rebreather data
          setpoint: sample.setpoint,
          ppO2: sample.ppo2,
          cns: sample.cns,
          ndl: sample.ndl,
          ceiling: sample.ceiling,
          ascentRate: sample.ascentRate,
          rbt: sample.rbt,
          decoType: sample.decoType,
          decoTime: sample.decoTime,
          decoDepth: sample.decoDepth,
          tts: sample.tts,
          o2Sensor1: sample.o2Sensor1,
          o2Sensor2: sample.o2Sensor2,
          o2Sensor3: sample.o2Sensor3,
          o2Sensor4: sample.o2Sensor4,
          o2Sensor5: sample.o2Sensor5,
          o2Sensor6: sample.o2Sensor6,
          o2SensorMv1: sample.o2SensorMv1,
          o2SensorMv2: sample.o2SensorMv2,
          o2SensorMv3: sample.o2SensorMv3,
          o2SensorMv4: sample.o2SensorMv4,
          o2SensorMv5: sample.o2SensorMv5,
          o2SensorMv6: sample.o2SensorMv6,
          aveloBuoyancy: sample.aveloBuoyancy,
          aveloGasRemaining: sample.aveloGasRemaining,
          computerRmv: sample.computerRmv,
          trim: sample.trim,
          n2Load: sample.n2Load,
        ),
      );
    }

    return points;
  }

  /// Convert a downloaded dive's tank data to TankData.
  ///
  /// This extracts tank information including gas mix and pressures. With
  /// [trimTankPressureAtSurfacing], the "Tank pressure at surfacing" setting
  /// of the diver the dive is filed under, each end pressure the setting
  /// decides is read again with it, since a live download was parsed before
  /// that diver was known (issue #5000); null keeps the parsed end pressure.
  List<TankData> parseTanks(
    DownloadedDive dive, {
    bool? trimTankPressureAtSurfacing,
  }) => [
    for (final tank in dive.tanks)
      tankDataFrom(
        trimTankPressureAtSurfacing == null
            ? tank
            : tank.endPressureFor(atSurfacing: trimTankPressureAtSurfacing),
      ),
  ];

  /// One [DownloadedTank] as the repository's [TankData]. Shared with the
  /// re-parse path so both apply the transmitter registry to the same shape.
  static TankData tankDataFrom(DownloadedTank tank) => TankData(
    index: tank.index,
    o2Percent: tank.o2Percent,
    hePercent: tank.hePercent,
    startPressure: tank.startPressure,
    endPressure: tank.endPressure,
    volumeLiters: tank.volumeLiters,
    role: tank.role,
    roleSource: tank.roleSource?.name,
    transmitterSerial: tank.transmitterSerial,
    mixRecorded: tank.mixRecorded,
    unusedOcGas: tank.unusedOcGas,
  );

  /// Convert a downloaded dive's gas switches to GasSwitchData.
  List<GasSwitchData> parseGasSwitches(DownloadedDive dive) {
    return dive.gasSwitches
        .map(
          (s) => GasSwitchData(
            timestamp: s.timeSeconds,
            depth: s.depth,
            toTankIndex: s.toTankIndex,
          ),
        )
        .toList();
  }

  /// Extract temperature range from a dive's profile.
  ({double? min, double? max}) extractTemperatureRange(
    List<ProfileSample> profile,
  ) {
    final temps = profile
        .map((s) => s.temperature)
        .whereType<double>()
        .toList();

    if (temps.isEmpty) {
      return (min: null, max: null);
    }

    return (
      min: temps.reduce((a, b) => a < b ? a : b),
      max: temps.reduce((a, b) => a > b ? a : b),
    );
  }
}

/// Information about a detected safety stop.
class SafetyStopInfo {
  final int startTime; // seconds from dive start
  final int duration; // seconds
  final double depth; // meters

  const SafetyStopInfo({
    required this.startTime,
    required this.duration,
    required this.depth,
  });
}

/// Information about ascent rate at a point.
class AscentRateInfo {
  final int timeSeconds;
  final double depth;
  final double rateMetersPerMin;
  final AscentRateSeverity severity;

  const AscentRateInfo({
    required this.timeSeconds,
    required this.depth,
    required this.rateMetersPerMin,
    required this.severity,
  });
}

/// Severity levels for ascent rate.
enum AscentRateSeverity {
  safe, // < 9 m/min
  warning, // 9-12 m/min
  critical, // > 12 m/min
}
