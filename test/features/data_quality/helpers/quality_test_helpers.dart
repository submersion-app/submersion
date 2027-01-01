import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/services/starter_cylinder.dart';

/// Minimal dive for pure detector tests. If domain.Dive gains required
/// constructor parameters, extend HERE only.
domain.Dive makeTestDive({
  String id = 'd1',
  DateTime? entry,
  Duration? runtime = const Duration(minutes: 40),
  double? maxDepth = 30.0,
  double? avgDepth,
  double? waterTemp,
  String? serial,
  List<domain.DiveTank> tanks = const [],
  String? diverId,
  DiveMode diveMode = DiveMode.oc,
}) => domain.Dive(
  id: id,
  diverId: diverId,
  dateTime: entry ?? DateTime.utc(2026, 7, 1, 10),
  entryTime: entry ?? DateTime.utc(2026, 7, 1, 10),
  runtime: runtime,
  maxDepth: maxDepth,
  avgDepth: avgDepth,
  waterTemp: waterTemp,
  diveComputerSerial: serial,
  tanks: tanks,
  diveMode: diveMode,
);

DiveQualityContext makeContext({
  required domain.Dive dive,
  DateTime? now,
  List<DiveDataSource> sources = const [],
  List<QualitySample> samples = const [],
  Map<String, List<QualitySample>> sourceSamples = const {},
  Map<String, List<QualityPressureSample>> pressures = const {},
  Map<String, List<QualityPressureSample>> ownComputerPressures = const {},
  List<QualityNeighbor> neighbors = const [],
  List<GasSwitch> gasSwitches = const [],
  double ppO2MaxBar = 1.6,
  int? primarySampleCount,
  Set<String> knownTransmitterSerials = const {},
  Set<String> mismatchedTransmitterSerials = const {},
  // Fixtures describe a pristine download unless they say otherwise. Pass
  // null to model "nobody checked", which the delete-duplicate verdict treats
  // as a reason to withhold itself (#1720).
  bool? carriesDiverData = false,
  List<SharedGearOverlap> sharedGearOverlaps = const [],
  Map<String, TericSourceSerials> tericSerialCorrections = const {},
  StarterCylinder? starterCylinder,
  QualityProfileMatch? profileMatch,
  Map<String, int> sourcePlacements = const {},
}) => DiveQualityContext(
  dive: dive,
  now: now ?? DateTime.utc(2026, 7, 17, 12),
  sources: sources,
  primarySamples: samples,
  sourceSamples: sourceSamples,
  primarySampleCount: primarySampleCount,
  carriesDiverData: carriesDiverData,
  tanks: dive.tanks,
  pressuresByTankId: pressures,
  ownComputerPressuresByTankId: ownComputerPressures,
  gasSwitches: gasSwitches,
  neighbors: neighbors,
  ppO2MaxBar: ppO2MaxBar,
  knownTransmitterSerials: knownTransmitterSerials,
  mismatchedTransmitterSerials: mismatchedTransmitterSerials,
  sharedGearOverlaps: sharedGearOverlaps,
  tericSerialCorrections: tericSerialCorrections,
  starterCylinder: starterCylinder,
  profileMatch: profileMatch,
  sourcePlacements: sourcePlacements,
);

/// Descend to [depth] at t=0..60, hold, surface in the last minute.
/// Interval fixed at 10 s.
List<QualitySample> flatProfile({
  double depth = 30,
  int durationSeconds = 2400,
  double? temp,
}) => [
  for (var t = 0; t <= durationSeconds; t += 10)
    QualitySample(
      t: t,
      depth: t < 60
          ? depth * (t / 60)
          : (t > durationSeconds - 60
                ? depth * ((durationSeconds - t) / 60)
                : depth),
      temp: temp,
    ),
];
