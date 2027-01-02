import 'dart:typed_data';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/computer_tissue_snapshot.dart';

/// Phases of the download process.
enum DownloadPhase {
  initializing,
  connecting,
  pinRequired,
  enumerating,
  downloading,
  processing,
  complete,
  error,
  cancelled,
}

/// Progress information during dive download.
class DownloadProgress {
  /// Index of the current dive being downloaded (1-based)
  final int currentDive;

  /// Total number of dives to download
  final int totalDives;

  /// Overall progress as a percentage (0.0 - 1.0)
  final double percentage;

  /// Human-readable status message
  final String status;

  /// Current phase of the download
  final DownloadPhase phase;

  const DownloadProgress({
    required this.currentDive,
    required this.totalDives,
    required this.percentage,
    required this.status,
    required this.phase,
  });

  /// Initial progress state
  factory DownloadProgress.initial() => const DownloadProgress(
    currentDive: 0,
    totalDives: 0,
    percentage: 0.0,
    status: 'Preparing...',
    phase: DownloadPhase.initializing,
  );

  /// Create a connecting progress state
  factory DownloadProgress.connecting() => const DownloadProgress(
    currentDive: 0,
    totalDives: 0,
    percentage: 0.0,
    status: 'Connecting to device...',
    phase: DownloadPhase.connecting,
  );

  /// Create a downloading progress state.
  ///
  /// [current] and [total] are byte-level progress values from
  /// libdivecomputer's DC_EVENT_PROGRESS (NOT dive counts).
  factory DownloadProgress.downloading(int current, int total) =>
      DownloadProgress(
        currentDive: current,
        totalDives: total,
        percentage: total > 0 ? current / total : 0.0,
        status: 'Downloading dives...',
        phase: DownloadPhase.downloading,
      );

  /// Create a complete progress state
  factory DownloadProgress.complete(int total) => DownloadProgress(
    currentDive: total,
    totalDives: total,
    percentage: 1.0,
    status: 'Download complete',
    phase: DownloadPhase.complete,
  );

  /// Whether the download is complete
  bool get isComplete => phase == DownloadPhase.complete;
}

/// A dive as downloaded from the dive computer.
///
/// This is the raw data structure before import into the app's database.
class DownloadedDive {
  /// Computer-assigned dive number
  final int? diveNumber;

  /// Start time of the dive
  final DateTime startTime;

  /// Whether the source reported [startTime]. False when it reported none
  /// and [startTime] is the moment of the download, a stand-in the diver can
  /// see and correct; nothing is placed by it, such as the trip whose dates
  /// cover it (issue #3022).
  final bool startTimeReported;

  /// Total dive duration in seconds
  final int durationSeconds;

  /// Maximum depth in meters
  final double maxDepth;

  /// Average depth in meters (if available)
  final double? avgDepth;

  /// Minimum temperature in Celsius (if available)
  final double? minTemperature;

  /// Maximum temperature in Celsius (if available)
  final double? maxTemperature;

  /// Atmospheric pressure in bar the computer measured at the surface (if
  /// available)
  final double? surfacePressure;

  /// GPS entry/exit fixes in decimal degrees (Shearwater Swift), if available
  final double? entryLatitude;
  final double? entryLongitude;
  final double? exitLatitude;
  final double? exitLongitude;

  /// Depth-time profile points
  final List<ProfileSample> profile;

  /// Tank/cylinder information
  final List<DownloadedTank> tanks;

  /// Gas switch events
  final List<GasSwitchEvent> gasSwitches;

  /// Raw fingerprint for duplicate detection
  final String? fingerprint;

  /// Deco algorithm name: "buhlmann", "vpm", "rgbm", "dciem"
  final String? decoAlgorithm;

  /// Gradient factor low (0-100)
  final int? gfLow;

  /// Gradient factor high (0-100)
  final int? gfHigh;

  /// Personal deco conservatism adjustment
  final int? decoConservatism;

  /// Dive-level tissue state the computer itself reported (start/end
  /// compartment loadings), when the source carries one. Never computed by
  /// the app; persisted verbatim on the dive. CNS and OTU are [cnsStart],
  /// [cnsEnd] and [otu], never the snapshot (issue #2555).
  final ComputerTissueSnapshot? computerTissue;

  /// Dive events from the computer
  final List<DownloadedEvent> events;

  /// Raw dive data bytes from libdivecomputer (for re-parse)
  final Uint8List? rawData;

  /// Raw fingerprint bytes from libdivecomputer
  final Uint8List? rawFingerprint;

  /// Breathing/logging mode reported by the computer (oc/ccr/scr/gauge).
  final DiveMode diveMode;

  /// CCR/SCR diluent gas mix (issue #1879), derived from the first cylinder
  /// tagged [TankRole.diluent] in [tanks]. Null when no tank carries that
  /// role, e.g. the computer's transmitter naming does not follow the
  /// O/D convention libdivecomputer relies on.
  final double? diluentO2;

  /// Helium fraction of [diluentO2], 0.0 for a helium-free diluent.
  final double? diluentHe;

  /// Bottom time in seconds as the source itself counted it, when it reports
  /// one (Garmin's FIT dive_summary). Null for libdivecomputer downloads,
  /// whose bottom time is derived from the profile on import instead.
  final int? bottomTimeSeconds;

  /// Surface interval before this dive in seconds, as the source reported it.
  final int? surfaceIntervalSeconds;

  /// Water type the computer was set to for this dive, when it reports one.
  final WaterType? waterType;

  /// CNS% at the start of the dive, as the source reported it (what earlier
  /// dives left). Stored as `dives.cns_start`; null leaves the column at its
  /// default of 0.
  final double? cnsStart;

  /// CNS% at the end of the dive, as the source reported it. When null the
  /// import falls back to the highest per-sample CNS in [profile].
  final double? cnsEnd;

  /// Oxygen toxicity units accumulated over the dive, as the source reported
  /// them.
  final double? otu;

  const DownloadedDive({
    this.diveNumber,
    required this.startTime,
    this.startTimeReported = true,
    required this.durationSeconds,
    required this.maxDepth,
    this.avgDepth,
    this.minTemperature,
    this.maxTemperature,
    this.surfacePressure,
    this.entryLatitude,
    this.entryLongitude,
    this.exitLatitude,
    this.exitLongitude,
    required this.profile,
    this.tanks = const [],
    this.gasSwitches = const [],
    this.fingerprint,
    this.decoAlgorithm,
    this.gfLow,
    this.gfHigh,
    this.decoConservatism,
    this.computerTissue,
    this.diveMode = DiveMode.oc,
    this.events = const [],
    this.rawData,
    this.rawFingerprint,
    this.diluentO2,
    this.diluentHe,
    this.bottomTimeSeconds,
    this.surfaceIntervalSeconds,
    this.waterType,
    this.cnsStart,
    this.cnsEnd,
    this.otu,
  });

  /// Duration as a Duration object
  Duration get duration => Duration(seconds: durationSeconds);

  /// End time of the dive
  DateTime get endTime => startTime.add(duration);
}

/// A profile sample point from the dive computer.
class ProfileSample {
  /// Time offset from dive start in seconds
  final int timeSeconds;

  /// Depth in meters
  final double depth;

  /// Temperature in Celsius (if available)
  final double? temperature;

  /// Tank pressure in bar (if available)
  final double? pressure;

  /// Tank index for pressure (0-based)
  final int? tankIndex;

  /// Every tank's pressure in bar at this sample, indexed by tank index, with
  /// null where that tank reported nothing. libdivecomputer reports one
  /// pressure per air-integrated transmitter, so a single sample can carry
  /// several; [pressure]/[tankIndex] hold only the last of them (issue #1223).
  /// Null when the source reports at most one pressure per sample.
  final List<double?>? tankPressures;

  /// Heart rate in bpm (if available)
  final int? heartRate;

  /// Compass heading in degrees (0-359); null when not reported.
  final double? heading;

  /// CCR setpoint in bar (if available)
  final double? setpoint;

  /// ppO2 in bar (for CCR)
  final double? ppo2;

  /// CNS % at this point
  final double? cns;

  /// NDL in seconds (if in no-deco)
  final int? ndl;

  /// Deco ceiling in meters (if in deco)
  final double? ceiling;

  /// Ascent rate in m/min
  final double? ascentRate;

  /// Remaining bottom time in seconds
  final int? rbt;

  /// Deco type: 0=NDL, 1=safety, 2=deco, 3=deep
  final int? decoType;

  /// NDL seconds or deco stop time remaining
  final int? decoTime;

  /// Deco stop depth in meters
  final double? decoDepth;

  /// Time to surface in seconds
  final int? tts;

  /// Individual CCR O2 cell ppO2 readings in bar (sensor 1..6), null when that
  /// cell has no reading. [ppo2] holds the aggregate/computed value.
  final double? o2Sensor1;
  final double? o2Sensor2;
  final double? o2Sensor3;
  final double? o2Sensor4;
  final double? o2Sensor5;
  final double? o2Sensor6;

  /// Raw O2 cell output in millivolts (sensor 1..6), null when that cell
  /// reports none. Present even when the matching [o2Sensor1]..[o2Sensor6] is
  /// null because the logged calibration could not be trusted (issue #810).
  final int? o2SensorMv1;
  final int? o2SensorMv2;
  final int? o2SensorMv3;
  final int? o2SensorMv4;
  final int? o2SensorMv5;
  final int? o2SensorMv6;

  /// Shearwater Avelo mode (issue #4664): the computer's buoyancy figure in
  /// kilograms (negative is heavy), the Hydrotank's gas remaining in percent
  /// and the computer's own RMV in litres per minute.
  final double? aveloBuoyancy;
  final int? aveloGasRemaining;
  final double? computerRmv;

  /// The computer's own pitch in degrees, positive head up (Halcyon Symbios,
  /// issue #5098); null when the computer logs none.
  final double? trim;

  /// Computer-reported aggregate N2 tissue loading, whole percent (Garmin,
  /// issue #5447); null when the computer logs none.
  final int? n2Load;

  const ProfileSample({
    required this.timeSeconds,
    required this.depth,
    this.temperature,
    this.pressure,
    this.tankIndex,
    this.tankPressures,
    this.heartRate,
    this.heading,
    this.setpoint,
    this.ppo2,
    this.cns,
    this.ndl,
    this.ceiling,
    this.ascentRate,
    this.rbt,
    this.decoType,
    this.decoTime,
    this.decoDepth,
    this.tts,
    this.o2Sensor1,
    this.o2Sensor2,
    this.o2Sensor3,
    this.o2Sensor4,
    this.o2Sensor5,
    this.o2Sensor6,
    this.o2SensorMv1,
    this.o2SensorMv2,
    this.o2SensorMv3,
    this.o2SensorMv4,
    this.o2SensorMv5,
    this.o2SensorMv6,
    this.aveloBuoyancy,
    this.aveloGasRemaining,
    this.computerRmv,
    this.trim,
    this.n2Load,
  });
}

/// A cylinder end pressure that the "Tank pressure at surfacing" setting
/// changes: what the computer logged, and the reading when the diver surfaced
/// (issue #1092).
///
/// A live download is parsed before the diver it is filed under is known, so
/// the tank keeps both and the import picks one with that diver's setting
/// (issue #5000).
class SurfacingEndPressure {
  const SurfacingEndPressure({
    required this.asLogged,
    required this.atSurfacing,
  });

  /// The end pressure as the computer reported it, in bar.
  final double asLogged;

  /// The cylinder's reading when the diver surfaced, in bar.
  final double atSurfacing;

  @override
  bool operator ==(Object other) =>
      other is SurfacingEndPressure &&
      other.asLogged == asLogged &&
      other.atSurfacing == atSurfacing;

  @override
  int get hashCode => Object.hash(asLogged, atSurfacing);

  @override
  String toString() =>
      'SurfacingEndPressure(asLogged: $asLogged, atSurfacing: $atSurfacing)';
}

/// Tank/cylinder information from the dive computer.
class DownloadedTank {
  /// Tank index (0-based)
  final int index;

  /// O2 percentage
  final double o2Percent;

  /// He percentage (for trimix)
  final double hePercent;

  /// Starting pressure in bar
  final double? startPressure;

  /// Ending pressure in bar
  final double? endPressure;

  /// Tank volume in liters
  final double? volumeLiters;

  /// Inferred cylinder role (a [TankRole] name, e.g. 'deco'), or null to use
  /// the default. Derived from the computer's tank usage / the gas mix.
  final String? role;

  /// Where [role] came from when the computer took it from something
  /// unverified, such as the transmitter's name (issue #2595); null when the
  /// role is the computer's own data or the app's gas heuristic.
  final TankRoleSource? roleSource;

  /// Serial of the air-integration transmitter that reported this tank, or
  /// null when the computer did not report one. Two computers paired to the
  /// same transmitter logged the same cylinder.
  final String? transmitterSerial;

  /// False when the computer gave this tank no gas of its own and the
  /// resolver filled in a default (100% for an oxygen supply, air
  /// otherwise), as on every Shearwater transmitter it cannot link to a
  /// mix (issue #3307). A later step must never write that default over a
  /// mix someone fixed.
  final bool mixRecorded;

  /// True for a cylinder made from a gas on a rebreather computer's gas list
  /// that no transmitter read, that the computer tagged with no usage, and
  /// that the diver never breathed (issue #3668). The cylinder is still
  /// resolved; a writer drops it when the diver asks for that, after the
  /// bailout transmitter claim has seen it.
  final bool unusedOcGas;

  /// Both end pressures when the surfacing setting decides between them, or
  /// null when it changes nothing. [endPressure] holds the one the setting
  /// read at parse time chose; [endPressureFor] picks again with another.
  final SurfacingEndPressure? surfacingEnd;

  const DownloadedTank({
    required this.index,
    required this.o2Percent,
    this.hePercent = 0.0,
    this.startPressure,
    this.endPressure,
    this.volumeLiters,
    this.role,
    this.roleSource,
    this.transmitterSerial,
    this.mixRecorded = true,
    this.unusedOcGas = false,
    this.surfacingEnd,
  });

  /// This tank with its end pressure read at surfacing or as logged, as
  /// [atSurfacing] asks: the "Tank pressure at surfacing" setting of the diver
  /// the dive is filed under. The same tank when [surfacingEnd] is null.
  DownloadedTank endPressureFor({required bool atSurfacing}) {
    final choice = surfacingEnd;
    if (choice == null) return this;
    return copyWith(
      endPressure: atSurfacing ? choice.atSurfacing : choice.asLogged,
    );
  }

  DownloadedTank copyWith({
    int? index,
    double? o2Percent,
    double? hePercent,
    double? startPressure,
    double? endPressure,
    double? volumeLiters,
    String? role,
    TankRoleSource? roleSource,
    String? transmitterSerial,
    bool? mixRecorded,
    bool? unusedOcGas,
    SurfacingEndPressure? surfacingEnd,
  }) => DownloadedTank(
    index: index ?? this.index,
    o2Percent: o2Percent ?? this.o2Percent,
    hePercent: hePercent ?? this.hePercent,
    startPressure: startPressure ?? this.startPressure,
    endPressure: endPressure ?? this.endPressure,
    volumeLiters: volumeLiters ?? this.volumeLiters,
    role: role ?? this.role,
    roleSource: roleSource ?? this.roleSource,
    transmitterSerial: transmitterSerial ?? this.transmitterSerial,
    mixRecorded: mixRecorded ?? this.mixRecorded,
    unusedOcGas: unusedOcGas ?? this.unusedOcGas,
    surfacingEnd: surfacingEnd ?? this.surfacingEnd,
  );

  /// Whether this is air (21% O2)
  bool get isAir => o2Percent >= 20.5 && o2Percent <= 21.5 && hePercent == 0.0;

  /// Whether this is nitrox
  bool get isNitrox => o2Percent > 21.5 && hePercent == 0.0;

  /// Whether this is trimix
  bool get isTrimix => hePercent > 0.0;

  /// Gas mix name (e.g., "Air", "EAN32", "TMX 18/45")
  String get gasName {
    if (isAir) return 'Air';
    if (isTrimix) {
      return 'TMX ${o2Percent.round()}/${hePercent.round()}';
    }
    return 'EAN${o2Percent.round()}';
  }
}

/// A gas switch event from the dive.
class GasSwitchEvent {
  /// Time offset from dive start in seconds
  final int timeSeconds;

  /// Depth at switch in meters
  final double depth;

  /// Tank index switched to (0-based)
  final int toTankIndex;

  const GasSwitchEvent({
    required this.timeSeconds,
    required this.depth,
    required this.toTankIndex,
  });
}

/// A dive event from the dive computer.
class DownloadedEvent {
  /// Time offset from dive start in seconds
  final int timeSeconds;

  /// Event type string from libdivecomputer
  final String type;

  /// Event flags (if available)
  final int? flags;

  /// Event value (if available)
  final int? value;

  const DownloadedEvent({
    required this.timeSeconds,
    required this.type,
    this.flags,
    this.value,
  });
}
