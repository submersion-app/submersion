import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_request.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/breathing_gas_switches.dart';

/// A snapshot's tanks, switches and pressure series, breathing gas only.
typedef _BreathingGas = ({
  List<DiveTank> tanks,
  List<ScenarioGasSwitch> gasSwitches,
  Map<String, List<TankPressureSample>> tankPressures,
});

/// What a `.sublab` file carries about the dive so a recipient without it
/// can run the scenario: inputs only (profile, tanks, switches, pressures,
/// deco settings), never results.
class DiveSnapshot extends Equatable {
  const DiveSnapshot({
    required this.diveId,
    required this.diveDateTime,
    this.siteName,
    this.diveMode = DiveMode.oc,
    this.gfLow,
    this.gfHigh,
    this.altitudeMeters,
    this.waterType,
    this.surfacePressureBar,
    this.setpointHigh,
    this.setpointLow,
    this.scrInjectionRate,
    this.assumedVo2,
    this.diluentGas,
    this.tanks = const [],
    this.gasSwitches = const [],
    this.profile = const [],
    this.tankPressures = const {},
    this.computerName,
  });

  final String diveId;
  final DateTime diveDateTime;
  final String? siteName;
  final DiveMode diveMode;
  final int? gfLow;
  final int? gfHigh;
  final double? altitudeMeters;
  final WaterType? waterType;
  final double? surfacePressureBar;
  final double? setpointHigh;
  final double? setpointLow;

  /// The SCR injection model: injection rate (L/min at the surface), the
  /// assumed metabolic O2 consumption, and the supply (diluent) gas. Absent
  /// from files written before these fields existed.
  final double? scrInjectionRate;
  final double? assumedVo2;
  final GasMix? diluentGas;
  final List<DiveTank> tanks;
  final List<ScenarioGasSwitch> gasSwitches;
  final List<DiveProfilePoint> profile;
  final Map<String, List<TankPressureSample>> tankPressures;
  final String? computerName;

  /// From a logged dive and its primary profile, holding breathing gas only
  /// (see [_breathingOnly]).
  factory DiveSnapshot.fromDive({
    required Dive dive,
    required List<DiveProfilePoint> profile,
    required List<ScenarioGasSwitch> gasSwitches,
    required Map<String, List<TankPressureSample>> tankPressures,
    String? siteName,
    String? computerName,
  }) {
    final gas = _breathingOnly(dive.tanks, gasSwitches, tankPressures);
    return DiveSnapshot(
      diveId: dive.id,
      diveDateTime: dive.dateTime,
      siteName: siteName ?? dive.site?.name,
      diveMode: dive.diveMode,
      gfLow: dive.gradientFactorLow,
      gfHigh: dive.gradientFactorHigh,
      // The dive's own conditions, else its site's (issues #1427, #5040).
      altitudeMeters: dive.effectiveAltitude,
      waterType: dive.effectiveWaterType,
      surfacePressureBar: dive.surfacePressure,
      setpointHigh: dive.setpointHigh,
      setpointLow: dive.setpointLow,
      scrInjectionRate: dive.scrInjectionRate,
      assumedVo2: dive.assumedVo2,
      diluentGas: dive.diluentGas,
      tanks: gas.tanks,
      gasSwitches: gas.gasSwitches,
      profile: [
        for (final p in profile)
          DiveProfilePoint(
            timestamp: p.timestamp,
            depth: p.depth,
            temperature: p.temperature,
            setpoint: p.setpoint,
            ppO2: p.ppO2,
          ),
      ],
      tankPressures: gas.tankPressures,
      computerName: computerName,
    );
  }

  /// [tanks], [switches] and [pressures] holding breathing gas only: a suit
  /// inflation bottle is never played (issue #4243), so a snapshot names
  /// none, whether built from a dive or read from a file someone else wrote.
  /// A switch to one moves to the breathing cylinder on its mix or goes, as
  /// every breathing gas reading takes it, and its pressure series is left
  /// out, where it would otherwise come back on import as a series with no
  /// cylinder and count toward SAC. Returns the same lists when there is no
  /// bottle.
  static _BreathingGas _breathingOnly(
    List<DiveTank> tanks,
    List<ScenarioGasSwitch> switches,
    Map<String, List<TankPressureSample>> pressures,
  ) {
    final bottles = {
      for (final t in tanks)
        if (!t.role.isBreathingGas) t.id,
    };
    // A surface supply hose is breathed, so it stays, but it has no
    // pressure (issue #5753): a series it kept from the cylinder it was
    // converted from is left out, never read as its gas use.
    final unpressured = {
      ...bottles,
      for (final t in tanks)
        if (!t.role.isCylinder) t.id,
    };
    if (unpressured.isEmpty) {
      return (tanks: tanks, gasSwitches: switches, tankPressures: pressures);
    }
    if (bottles.isEmpty) {
      return (
        tanks: tanks,
        gasSwitches: switches,
        tankPressures: {
          for (final e in pressures.entries)
            if (!unpressured.contains(e.key)) e.key: e.value,
        },
      );
    }
    return (
      tanks: [
        for (final t in tanks)
          if (t.role.isBreathingGas) t,
      ],
      gasSwitches: breathingSwitchesOf(
        switches,
        tanks,
        tankIdOf: (s) => s.tankId,
        moveTo: (s, tank) =>
            ScenarioGasSwitch(timestamp: s.timestamp, tankId: tank.id),
      ),
      tankPressures: {
        for (final e in pressures.entries)
          if (!unpressured.contains(e.key)) e.key: e.value,
      },
    );
  }

  Map<String, Object?> toJson() => {
    'diveId': diveId,
    'diveDateTime': diveDateTime.toUtc().toIso8601String(),
    'siteName': siteName,
    'diveMode': diveMode.name,
    'gfLow': gfLow,
    'gfHigh': gfHigh,
    'altitudeMeters': altitudeMeters,
    'waterType': waterType?.name,
    'surfacePressureBar': surfacePressureBar,
    'setpointHigh': setpointHigh,
    'setpointLow': setpointLow,
    if (scrInjectionRate != null) 'scrInjectionRate': scrInjectionRate,
    if (assumedVo2 != null) 'assumedVo2': assumedVo2,
    if (diluentGas != null) 'diluentO2': diluentGas!.o2,
    if (diluentGas != null) 'diluentHe': diluentGas!.he,
    'tanks': [
      for (final t in tanks)
        {
          'id': t.id,
          'name': t.name,
          'volume': t.volume,
          'workingPressure': t.workingPressure,
          'startPressure': t.startPressure,
          'endPressure': t.endPressure,
          'o2': t.gasMix.o2,
          'he': t.gasMix.he,
          'role': t.role.name,
        },
    ],
    'gasSwitches': [
      for (final s in gasSwitches)
        {'timestamp': s.timestamp, 'tankId': s.tankId},
    ],
    'profile': [
      for (final p in profile)
        {
          't': p.timestamp,
          'd': p.depth,
          if (p.temperature != null) 'temp': p.temperature,
          if (p.setpoint != null) 'sp': p.setpoint,
          if (p.ppO2 != null) 'ppO2': p.ppO2,
        },
    ],
    'tankPressures': {
      for (final e in tankPressures.entries)
        e.key: [
          for (final s in e.value) {'t': s.timestamp, 'bar': s.pressureBar},
        ],
    },
    'computerName': computerName,
  };

  factory DiveSnapshot.fromJson(Map<String, Object?> json) {
    T? enumByName<T extends Enum>(List<T> values, Object? name) {
      if (name is! String) return null;
      for (final v in values) {
        if (v.name == name) return v;
      }
      return null;
    }

    final tanks = <DiveTank>[
      for (final raw in (json['tanks'] as List? ?? const []))
        () {
          final m = (raw as Map).cast<String, Object?>();
          return DiveTank(
            id: m['id'] as String,
            name: m['name'] as String?,
            volume: (m['volume'] as num?)?.toDouble(),
            workingPressure: (m['workingPressure'] as num?)?.toDouble(),
            startPressure: (m['startPressure'] as num?)?.toDouble(),
            endPressure: (m['endPressure'] as num?)?.toDouble(),
            gasMix: GasMix(
              o2: (m['o2'] as num?)?.toDouble() ?? 21,
              he: (m['he'] as num?)?.toDouble() ?? 0,
            ),
            role: enumByName(TankRole.values, m['role']) ?? TankRole.backGas,
          );
        }(),
    ];
    final gas = _breathingOnly(
      tanks,
      [
        for (final raw in (json['gasSwitches'] as List? ?? const []))
          ScenarioGasSwitch(
            timestamp: ((raw as Map)['timestamp'] as num).toInt(),
            tankId: raw['tankId'] as String,
          ),
      ],
      {
        for (final e in ((json['tankPressures'] as Map?) ?? const {}).entries)
          e.key as String: [
            for (final raw in (e.value as List))
              TankPressureSample(
                timestamp: ((raw as Map)['t'] as num).toInt(),
                pressureBar: (raw['bar'] as num).toDouble(),
              ),
          ],
      },
    );
    return DiveSnapshot(
      diveId: json['diveId'] as String,
      diveDateTime: DateTime.parse(json['diveDateTime'] as String),
      siteName: json['siteName'] as String?,
      diveMode: enumByName(DiveMode.values, json['diveMode']) ?? DiveMode.oc,
      gfLow: (json['gfLow'] as num?)?.toInt(),
      gfHigh: (json['gfHigh'] as num?)?.toInt(),
      altitudeMeters: (json['altitudeMeters'] as num?)?.toDouble(),
      waterType: enumByName(WaterType.values, json['waterType']),
      surfacePressureBar: (json['surfacePressureBar'] as num?)?.toDouble(),
      setpointHigh: (json['setpointHigh'] as num?)?.toDouble(),
      setpointLow: (json['setpointLow'] as num?)?.toDouble(),
      scrInjectionRate: (json['scrInjectionRate'] as num?)?.toDouble(),
      assumedVo2: (json['assumedVo2'] as num?)?.toDouble(),
      diluentGas: json['diluentO2'] is num
          ? GasMix(
              o2: (json['diluentO2'] as num).toDouble(),
              he: (json['diluentHe'] as num?)?.toDouble() ?? 0,
            )
          : null,
      tanks: gas.tanks,
      gasSwitches: gas.gasSwitches,
      profile: [
        for (final raw in (json['profile'] as List? ?? const []))
          () {
            final m = (raw as Map).cast<String, Object?>();
            return DiveProfilePoint(
              timestamp: (m['t'] as num).toInt(),
              depth: (m['d'] as num).toDouble(),
              temperature: (m['temp'] as num?)?.toDouble(),
              setpoint: (m['sp'] as num?)?.toDouble(),
              ppO2: (m['ppO2'] as num?)?.toDouble(),
            );
          }(),
      ],
      tankPressures: gas.tankPressures,
      computerName: json['computerName'] as String?,
    );
  }

  @override
  List<Object?> get props => [
    diveId,
    diveDateTime,
    siteName,
    diveMode,
    gfLow,
    gfHigh,
    altitudeMeters,
    waterType,
    surfacePressureBar,
    setpointHigh,
    setpointLow,
    scrInjectionRate,
    assumedVo2,
    diluentGas,
    tanks,
    gasSwitches,
    profile,
    tankPressures,
    computerName,
  ];
}
