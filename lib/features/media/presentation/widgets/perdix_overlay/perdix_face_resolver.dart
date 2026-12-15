import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/data/services/gas_usage_segments_service.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/services/profile_position.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/instrument_sample.dart';
import 'package:submersion/features/dive_log/presentation/widgets/legend_candidates.dart';

/// Snapshot of dive computer readings at one moment of the dive, shaped for
/// the Perdix-style media overlay. Values are metric; formatting happens in
/// the widget layer.
class PerdixFaceData {
  final int diveTimeSeconds;
  final double? depthMeters;
  final double? runningMaxDepthMeters;
  final int? ndlSeconds;
  final double? ceilingMeters;
  final int? ttsSeconds;
  final double? temperatureCelsius;
  final String? gasLabel;
  final double? tankPressureBar;

  /// True when the dive has pressure readings at this moment but none to show
  /// for the cylinder in use, as opposed to a dive with no pressure data. The
  /// face then holds the CYL cell open with no value, which keeps the cells
  /// beside it from moving at a gas switch.
  final bool tankPressureMissing;
  final double? cnsPercent;
  final double? ppO2Bar;
  final bool inDeco;

  /// One reading per cylinder with pressure data, in tank order, when two or
  /// more cylinders have any; empty otherwise, and the face then shows the
  /// single [tankPressureBar] cell (#5142).
  final List<PerdixCylinderReading> cylinders;

  const PerdixFaceData({
    required this.diveTimeSeconds,
    this.depthMeters,
    this.runningMaxDepthMeters,
    this.ndlSeconds,
    this.ceilingMeters,
    this.ttsSeconds,
    this.temperatureCelsius,
    this.gasLabel,
    this.tankPressureBar,
    this.tankPressureMissing = false,
    this.cnsPercent,
    this.ppO2Bar,
    this.inDeco = false,
    this.cylinders = const [],
  });

  // Value equality: an export draws one image for seconds side by side
  // that read the same (issue #5143).
  List<Object?> get _fields => [
    diveTimeSeconds,
    depthMeters,
    runningMaxDepthMeters,
    ndlSeconds,
    ceilingMeters,
    ttsSeconds,
    temperatureCelsius,
    gasLabel,
    tankPressureBar,
    tankPressureMissing,
    cnsPercent,
    ppO2Bar,
    inDeco,
    // Each cylinder's reading: a pressure or the cylinder breathed changing
    // is a new image.
    cylinders.length,
    ...cylinders,
  ];

  @override
  bool operator ==(Object other) {
    if (other is! PerdixFaceData) return false;
    final a = _fields, b = other._fields;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_fields);
}

/// What a cylinder in the overlay's cylinder row is called: its side for a
/// sidemount cylinder, its CCR role for the oxygen supply and diluent, its
/// gas for any other, or [unknown] when no tank on the dive matches the
/// pressure series. The face turns it into localized text.
enum PerdixCylinderKind { left, right, oxygen, diluent, gas, unknown }

/// One cylinder's reading at one moment of the dive.
class PerdixCylinderReading {
  final String tankId;
  final PerdixCylinderKind kind;

  /// The gas, as the GAS cell writes it; set for [PerdixCylinderKind.gas].
  final String? gasLabel;

  /// 1, 2, ... in tank order when another cylinder would carry the same
  /// label; null when the label is unique.
  final int? duplicateNumber;

  /// Null when this cylinder has no reading at this moment.
  final double? pressureBar;

  /// Whether this is the cylinder being breathed.
  final bool isActive;

  const PerdixCylinderReading({
    required this.tankId,
    required this.kind,
    this.gasLabel,
    this.duplicateNumber,
    this.pressureBar,
    this.isActive = false,
  });

  List<Object?> get _fields => [
    tankId,
    kind,
    gasLabel,
    duplicateNumber,
    pressureBar,
    isActive,
  ];

  @override
  bool operator ==(Object other) {
    if (other is! PerdixCylinderReading) return false;
    final a = _fields, b = other._fields;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_fields);
}

/// A cylinder row slot, fixed for the whole dive.
typedef _CylinderSlot = ({
  String tankId,
  PerdixCylinderKind kind,
  String? gasLabel,
  int? duplicateNumber,
});

/// Resolves [PerdixFaceData] for arbitrary dive-time seconds. Construct once
/// per dive data load (prefix-max depths and gas segments are precomputed);
/// [resolve] is cheap enough to call per video frame.
/// [gas]'s English name, for a face built without the app's language.
String perdixEnglishGasName(GasMix gas) => gas.name;

class PerdixFaceResolver {
  /// A face whose gas and active cylinder come from every cylinder in [tanks]
  /// and every switch in [gasSwitches], as one series breathed from the start.
  /// The media viewer builds its face with [PerdixFaceResolver.forSource],
  /// which scopes those to one computer the way the profile chart does.
  PerdixFaceResolver({
    required List<DiveProfilePoint> profile,
    ProfileAnalysis? analysis,
    List<DiveTank> tanks = const [],
    List<GasSwitchWithTank> gasSwitches = const [],
    Map<String, List<TankPressurePoint>>? tankPressures,
    String Function(GasMix gas) gasName = perdixEnglishGasName,
  }) : this._(
         profile: profile,
         analysis: analysis,
         tankPressures: tankPressures,
         tanks: tanks,
         gasName: gasName,
         gasSegments: profile.isEmpty
             ? const []
             : buildGasUsageSegments(
                 tanks: tanks,
                 gasSwitches: gasSwitches,
                 diveDurationSeconds: profile.last.timestamp,
                 firstSampleSeconds: profile.first.timestamp,
               ),
         activeTankIntervals: profile.isEmpty
             ? const {}
             : buildActiveTankIntervals(
                 tanks: tanks,
                 gasSwitches: gasSwitches,
                 diveDurationSeconds: profile.last.timestamp,
                 firstSampleSeconds: profile.first.timestamp,
               ),
       );

  /// The face of [computerId]'s series of [dive], [profile] being the points
  /// drawn for it. Its gas reads the profile chart's own gas strip
  /// ([activeGasUsageSegments]), and its active cylinder the same cylinders
  /// and switches ([computerGasInputs]), so the GAS and cylinder cells always
  /// agree with the chart and with the source's own ppO2 beside them. Another
  /// computer's record of a switch never moves this one's gas (#4300).
  ///
  /// Null [computerId] is every source drawn as one series (a single-source
  /// dive, or the consecutive halves of a Combine), so every switch counts.
  factory PerdixFaceResolver.forSource(
    Dive dive, {
    required List<DiveProfilePoint> profile,
    ProfileAnalysis? analysis,
    List<GasSwitchWithTank> gasSwitches = const [],
    Map<String, List<TankPressurePoint>>? tankPressures,
    String? computerId,
    String Function(GasMix gas) gasName = perdixEnglishGasName,
  }) {
    if (profile.isEmpty) {
      return PerdixFaceResolver._(
        profile: profile,
        analysis: analysis,
        tankPressures: tankPressures,
        tanks: const [],
        gasName: gasName,
        gasSegments: const [],
        activeTankIntervals: const {},
      );
    }
    final inputs = computerGasInputs(
      dive,
      gasSwitches: gasSwitches,
      computerId: computerId,
    );
    return PerdixFaceResolver._(
      profile: profile,
      analysis: analysis,
      tankPressures: tankPressures,
      tanks: inputs.tanks,
      gasName: gasName,
      gasSegments: activeGasUsageSegments(
        dive,
        gasSwitches: gasSwitches,
        profile: profile,
        computerId: computerId,
      ),
      activeTankIntervals: buildActiveTankIntervals(
        tanks: inputs.tanks,
        gasSwitches: inputs.gasSwitches,
        diveDurationSeconds: profile.last.timestamp,
        firstSampleSeconds: profile.first.timestamp,
        onLoop: dive.isRebreather,
      ),
    );
  }

  PerdixFaceResolver._({
    required List<DiveProfilePoint> profile,
    required ProfileAnalysis? analysis,
    required Map<String, List<TankPressurePoint>>? tankPressures,
    required List<DiveTank> tanks,
    required List<GasUsageSegment> gasSegments,
    required Map<String, List<({int start, int end})>> activeTankIntervals,
    required String Function(GasMix gas) gasName,
  }) : _profile = profile,
       _analysis = analysis,
       _tankPressures = tankPressures,
       _prefixMaxDepths = _computePrefixMax(profile),
       _gasSegments = gasSegments,
       _activeTankIntervals = activeTankIntervals,
       _gasName = gasName,
       _cylinderSlots = _computeCylinderSlots(tankPressures, tanks, gasName);

  final List<DiveProfilePoint> _profile;
  final ProfileAnalysis? _analysis;
  final Map<String, List<TankPressurePoint>>? _tankPressures;
  final List<double> _prefixMaxDepths;
  final List<GasUsageSegment> _gasSegments;

  /// Names a gas on the face in the app language (issue #5744).
  final String Function(GasMix gas) _gasName;
  final Map<String, List<({int start, int end})>> _activeTankIntervals;
  final List<_CylinderSlot> _cylinderSlots;

  bool get isAvailable => _profile.isNotEmpty;

  /// Every cylinder with a reading anywhere in the dive, in tank order, when
  /// there are two or more. A slot holds its place for the whole dive, so the
  /// row does not reflow when a transmitter drops a reading.
  static List<_CylinderSlot> _computeCylinderSlots(
    Map<String, List<TankPressurePoint>>? tankPressures,
    List<DiveTank> tanks,
    String Function(GasMix gas) gasName,
  ) {
    final withData = [
      for (final entry in (tankPressures ?? const {}).entries)
        if (entry.value.isNotEmpty) entry.key,
    ];
    if (withData.length < 2) return const [];
    final tanksById = {for (final tank in tanks) tank.id: tank};
    final named = [
      for (final tankId in sortTankIdsByOrder(withData, tanks))
        (
          tankId: tankId,
          kind: _kindOf(tanksById[tankId]),
          gasLabel: switch (tanksById[tankId]) {
            final tank? => gasName(tank.gasMix),
            null => null,
          },
        ),
    ];
    // Keyed on the label the face shows: a side, a CCR role or "unknown"
    // shows no gas, and the oxygen supply reads O2 like a pure-oxygen gas.
    String labelKey(
      ({String tankId, PerdixCylinderKind kind, String? gasLabel}) c,
    ) => switch (c.kind) {
      PerdixCylinderKind.gas => 'gas:${c.gasLabel}',
      PerdixCylinderKind.oxygen => 'gas:${gasName(const GasMix(o2: 100))}',
      _ => c.kind.name,
    };
    final totals = <String, int>{};
    for (final c in named) {
      totals.update(labelKey(c), (n) => n + 1, ifAbsent: () => 1);
    }
    final seen = <String, int>{};
    return [
      for (final c in named)
        (
          tankId: c.tankId,
          kind: c.kind,
          gasLabel: c.gasLabel,
          duplicateNumber: totals[labelKey(c)]! > 1
              ? seen.update(labelKey(c), (n) => n + 1, ifAbsent: () => 1)
              : null,
        ),
    ];
  }

  static PerdixCylinderKind _kindOf(DiveTank? tank) => switch (tank?.role) {
    null => PerdixCylinderKind.unknown,
    TankRole.sidemountLeft => PerdixCylinderKind.left,
    TankRole.sidemountRight => PerdixCylinderKind.right,
    TankRole.oxygenSupply => PerdixCylinderKind.oxygen,
    TankRole.diluent => PerdixCylinderKind.diluent,
    _ => PerdixCylinderKind.gas,
  };

  static List<double> _computePrefixMax(List<DiveProfilePoint> profile) {
    final result = List<double>.filled(profile.length, 0.0);
    var running = 0.0;
    for (var i = 0; i < profile.length; i++) {
      if (profile[i].depth > running) running = profile[i].depth;
      result[i] = running;
    }
    return result;
  }

  PerdixFaceData resolve(int diveTimeSeconds) {
    if (_profile.isEmpty) {
      return PerdixFaceData(diveTimeSeconds: diveTimeSeconds);
    }
    final clamped = diveTimeSeconds.clamp(
      _profile.first.timestamp,
      _profile.last.timestamp,
    );
    final sample = resolveSample(
      profile: _profile,
      analysis: _analysis,
      tankPressures: _tankPressures,
      timestamp: clamped,
    );
    final index = indexForTimestamp(_profile, clamped)!;
    final ceiling = sample.ceilingMeters;
    final tankPressure = _tankPressureAt(clamped, sample.tankPressuresBar);
    final activeTankId = _cylinderSlots.isEmpty
        ? null
        : _activeTankIdAt(clamped);
    return PerdixFaceData(
      diveTimeSeconds: clamped,
      depthMeters: sample.depthMeters,
      runningMaxDepthMeters: _prefixMaxDepths[index],
      ndlSeconds: sample.ndlSeconds,
      ceilingMeters: ceiling,
      ttsSeconds: sample.ttsSeconds,
      temperatureCelsius: sample.temperatureCelsius,
      gasLabel: _gasLabelAt(clamped),
      tankPressureBar: tankPressure,
      tankPressureMissing:
          tankPressure == null && sample.tankPressuresBar.isNotEmpty,
      cnsPercent: sample.cnsPercent,
      ppO2Bar: sample.ppO2Bar,
      inDeco: sample.inDeco || ((ceiling ?? 0) > 0),
      cylinders: [
        for (final slot in _cylinderSlots)
          PerdixCylinderReading(
            tankId: slot.tankId,
            kind: slot.kind,
            gasLabel: slot.gasLabel,
            duplicateNumber: slot.duplicateNumber,
            pressureBar: sample.tankPressuresBar[slot.tankId],
            isActive: slot.tankId == activeTankId,
          ),
      ],
    );
  }

  String? _gasLabelAt(int t) {
    if (_gasSegments.isEmpty) return null;
    for (final segment in _gasSegments) {
      if (t >= segment.startSeconds && t < segment.endSeconds) {
        return _gasName(segment.gasMix);
      }
    }
    // endSeconds is exclusive; the final second of the dive belongs to the
    // last segment.
    return t >= _gasSegments.last.endSeconds
        ? _gasName(_gasSegments.last.gasMix)
        : null;
  }

  /// The active cylinder's reading, or null when it has none. The face shows
  /// this beside the active gas, so another cylinder's pressure would read as
  /// a measurement of that gas (#4006). With no cylinder known to be active,
  /// a lone reading is all there is to show, and no gas label goes with it;
  /// among several, picking one would be a guess.
  double? _tankPressureAt(int t, Map<String, double> pressures) {
    final activeTankId = _activeTankIdAt(t);
    if (activeTankId != null) return pressures[activeTankId];
    return pressures.length == 1 ? pressures.values.single : null;
  }

  String? _activeTankIdAt(int t) {
    String? lastTank;
    var lastEnd = -1;
    for (final entry in _activeTankIntervals.entries) {
      for (final window in entry.value) {
        if (t >= window.start && t < window.end) return entry.key;
        if (window.end > lastEnd) {
          lastEnd = window.end;
          lastTank = entry.key;
        }
      }
    }
    // Interval ends are exclusive; the final second of the dive belongs to
    // the last window.
    return (lastEnd >= 0 && t >= lastEnd) ? lastTank : null;
  }
}
