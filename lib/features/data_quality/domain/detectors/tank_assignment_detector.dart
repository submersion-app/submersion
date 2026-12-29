import 'package:collection/collection.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/profile/surfacing_pressure.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/domain/quality_thresholds.dart';
import 'package:submersion/features/data_quality/domain/detectors/quality_detector.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/services/ccr_bailout_timeline.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';
import 'package:submersion/features/dive_log/domain/services/breathing_gas_switches.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';
import 'package:submersion/features/dive_log/domain/services/tank_usage_range.dart';

class TankAssignmentDetector extends QualityDetector {
  const TankAssignmentDetector();

  @override
  String get id => 'tank_assignment';
  // v4: an Avelo Hydrotank's purge is no drop on an inactive tank (#4657).
  // v5: the idle check starts on the back gas by role (#5607), and a curve
  // shared by one computer's cylinders of different gases or roles is a
  // copied series (#5608).
  // v6: a series copied onto a cylinder with a transmitter of its own is
  // reported too (#5810).
  // v7: a cylinder's drop is judged only by the switches of the computers
  // that logged it (#6023).
  @override
  int get version => 7;
  @override
  QualityCategory get category => QualityCategory.tank;

  @override
  List<QualityFinding> detect(DiveQualityContext ctx) {
    if (ctx.tanks.length < 2) return const [];
    final out = <QualityFinding>[];

    // Double-assigned transmitter: the same cylinder on the dive twice.
    //
    // Two tanks that carry the same transmitter serial are the same
    // cylinder by definition (the usual cause: two computers paired to one
    // transmitter, consolidated before serials were stored). Two tanks with
    // different serials are two cylinders however alike their curves: they
    // are reported only when one holds a reading copied from the other
    // ([_copiedAcrossTransmitters]). Without serials on both sides,
    // matching pressure series are the evidence.
    final tanksById = {for (final t in ctx.tanks) t.id: t};
    final tankIds = tanksById.keys.toList()..sort();
    for (var i = 0; i < tankIds.length; i++) {
      for (var j = i + 1; j < tankIds.length; j++) {
        final tankA = tanksById[tankIds[i]]!;
        final tankB = tanksById[tankIds[j]]!;
        final serialA = _serial(tankA);
        final serialB = _serial(tankB);
        final sameTransmitter = serialA != null && serialA == serialB;
        final seriesA = ctx.pressuresByTankId[tankIds[i]] ?? const [];
        final seriesB = ctx.pressuresByTankId[tankIds[j]] ?? const [];
        if (serialA != null &&
            serialB != null &&
            !sameTransmitter &&
            !_copiedAcrossTransmitters(tankA, tankB, seriesA, seriesB)) {
          continue;
        }

        final agreement = _seriesAgreement(seriesA, seriesB);
        final twinSeries =
            agreement != null &&
            agreement.samples >= QualityThresholds.twinSeriesMinSamples &&
            agreement.meanDiffBar < QualityThresholds.twinSeriesMeanDiffBar;
        if (!sameTransmitter && !twinSeries) continue;

        // Two cylinders on different gases are two cylinders: the same curve
        // on both is one transmitter's series copied onto the other, not a
        // cylinder listed twice (issue #5608). The one whose recorded start
        // and end match the series is the one it belongs to.
        final copiedSeries = holdsCopiedSeries(
          computerIdA: tankA.computerId,
          computerIdB: tankB.computerId,
          serialA: tankA.transmitterSerial,
          serialB: tankB.transmitterSerial,
          mixA: tankA.gasMix,
          mixB: tankB.gasMix,
          roleA: tankA.role,
          roleB: tankB.role,
          roleFromNameA: tankA.roleSource == TankRoleSource.transmitterName,
          roleFromNameB: tankB.roleSource == TankRoleSource.transmitterName,
        );
        final keepTankId = copiedSeries
            ? _ownerByRecord(tankA, tankB, seriesA)
            : null;
        // The repair deletes a cylinder's series only where it repeats the
        // other's over nearly all of it ([isRemovableCopy]): a short shared
        // stretch followed by readings of its own is not one, so its removal
        // is not offered, and no button does nothing.
        final removableA =
            copiedSeries &&
            isRemovableCopy(
              seriesA,
              seriesB,
              serial: tankA.transmitterSerial,
              otherSerial: tankB.transmitterSerial,
            );
        final removableB =
            copiedSeries &&
            isRemovableCopy(
              seriesB,
              seriesA,
              serial: tankB.transmitterSerial,
              otherSerial: tankA.transmitterSerial,
            );

        out.add(
          make(
            ctx,
            discriminator: 'twin:${tankIds[i]}|${tankIds[j]}',
            severity: QualitySeverity.warning,
            params: {
              'tankIdA': tankIds[i],
              'tankIdB': tankIds[j],
              'meanDiffBar': agreement?.meanDiffBar ?? 0.0,
              'sameTransmitter': sameTransmitter,
              if (copiedSeries) ...{
                'copiedSeries': true,
                'o2PercentA': tankA.gasMix.o2,
                'hePercentA': tankA.gasMix.he,
                'o2PercentB': tankB.gasMix.o2,
                'hePercentB': tankB.gasMix.he,
                'roleA': tankA.role.name,
                'roleB': tankB.role.name,
                'removableA': removableA,
                'removableB': removableB,
              },
              'keepTankId': ?keepTankId,
            },
          ),
        );
      }
    }

    // Consumption attributed to a tank the switch timeline says was idle.
    // A suit inflation bottle is never the gas in use, and a switch to it
    // counts against the breathing cylinder on its mix (issue #4243).
    final breathing = breathingTanks(ctx.tanks);
    final switches = breathingRawGasSwitches(ctx.gasSwitches, ctx.tanks);
    if (switches.isNotEmpty && breathing.isNotEmpty) {
      // Each computer logs its own switches, and a diver rarely switches two
      // computers in the same second, so a cylinder is judged only by the
      // timelines of the computers that logged it (issue #6023). On one
      // timeline built from every computer's switches, a stage in use looked
      // idle as soon as the other computer switched to its own.
      final timelines = _GasTimelines(ctx);

      for (final tank in ctx.tanks) {
        // A loop cylinder is not on the open-circuit timeline; see below. A
        // suit inflation bottle is never breathed, so its falling pressure
        // says nothing about the gas in use (issue #4243), and an Avelo
        // Hydrotank's falls when water is pushed out too (issue #4657).
        if (isLoopTankRole(tank.role.name) ||
            !tank.role.pressureMeasuresGasUse) {
          continue;
        }
        final series = ctx.pressuresByTankId[tank.id] ?? const [];
        if (series.length < 2) continue;
        // A computer that logged no switch says nothing about when its
        // cylinders were breathed, just as a dive with no switches is not
        // checked at all.
        final own = timelines.of(tank);
        if (own.isEmpty) continue;
        var total = 0.0;
        var inactive = 0.0;
        for (var i = 1; i < series.length; i++) {
          final d = series[i - 1].bar - series[i].bar;
          if (d <= 0) continue;
          total += d;
          final t = series[i].t;
          if (!_GasTimelines.inUse(tank.id, t, own)) {
            inactive += d;
          }
        }
        if (total > QualityThresholds.wrongTankMinTotalDropBar &&
            inactive / total >
                QualityThresholds.wrongTankInactiveDropFraction) {
          out.add(
            make(
              ctx,
              discriminator: 'inactive:${tank.id}',
              computerId: tank.computerId,
              severity: QualitySeverity.warning,
              params: {
                'tankId': tank.id,
                'tankOrder': tank.order,
                'inactiveDropBar': inactive,
                'totalDropBar': total,
              },
            ),
          );
        }
      }
      out.addAll(_loopTankFindings(ctx));
    }
    return out;
  }

  /// Loop cylinders (diluent, O2 supply) that drained like a bailout (issue
  /// #3652). Both drain whenever the diver is on the loop, and no computer
  /// logs that as a gas switch, so the one-active-tank timeline above would
  /// call an O2 supply's whole drop idle. A loop cylinder is idle only on
  /// open circuit, and is judged there by drain rate rather than by share:
  /// a constant-mass-flow O2 supply bleeds at one rate throughout. Judged by
  /// role alone, so a rebreather dive logged in the wrong mode is covered.
  List<QualityFinding> _loopTankFindings(DiveQualityContext ctx) {
    final candidates = [
      for (final t in ctx.tanks)
        if (isLoopTankRole(t.role.name) &&
            !_leftToRoleCheck(ctx, t) &&
            (_ownSeries(ctx, t)?.length ?? 0) >= 2)
          t,
    ];
    // Most dives in a library scan are open circuit: skip the profile walk.
    if (candidates.isEmpty) return const [];

    final roleById = {for (final t in ctx.tanks) t.id: t.role};
    // Re-targeted once for every candidate below (issue #4243).
    final breathingSwitches = breathingRawGasSwitches(
      ctx.gasSwitches,
      ctx.tanks,
    );
    final inWaterEnd = lastTimeBelowSurfaceThreshold(
      ctx.primarySamples.map((s) => (t: s.t, depth: s.depth)),
    );
    final out = <QualityFinding>[];
    for (final tank in candidates) {
      final series = _ownSeries(ctx, tank)!;
      // Only this cylinder's own computer's switches describe what was
      // breathed from it; a second computer logs its own switches, and the
      // merged series can be that computer's reading.
      final evidence = bailoutEvidence<String>(
        // A switch to a suit inflation bottle counts against the breathing
        // cylinder on its mix, never as a move off the loop (issue #4243).
        switches: [
          for (final sw in breathingSwitches)
            if (tank.computerId == null || sw.appliesTo(tank.computerId!))
              (t: sw.timestamp, tankKey: sw.tankId),
        ],
        isLoopTank: (id) => isLoopTankRole(roleById[id]?.name),
        pressures: {
          tank.id: [for (final s in series) (t: s.t, bar: s.bar)],
        },
        candidates: [tank.id],
        inWaterEndSeconds: inWaterEnd,
      );
      for (final e in evidence ?? const <BailoutEvidence<String>>[]) {
        out.add(
          make(
            ctx,
            discriminator: 'inactive:${tank.id}',
            computerId: tank.computerId,
            severity: QualitySeverity.warning,
            params: {
              'tankId': tank.id,
              'tankOrder': tank.order,
              'inactiveDropBar': e.ocDropBar,
              'totalDropBar': _totalDrop(series),
            },
          ),
        );
      }
    }
    return out;
  }

  /// [tank]'s own computer's reading, or the merged series when no computer
  /// owns it.
  static List<QualityPressureSample>? _ownSeries(
    DiveQualityContext ctx,
    DiveTank tank,
  ) =>
      ctx.ownComputerPressuresByTankId[tank.id] ??
      ctx.pressuresByTankId[tank.id];

  /// A name-derived loop role on a CCR dive, which `TransmitterRoleDetector`
  /// already judges by the same drain rates, with a repair that fixes the
  /// role. A second finding here would repeat it.
  static bool _leftToRoleCheck(DiveQualityContext ctx, DiveTank tank) =>
      ctx.dive.diveMode == DiveMode.ccr &&
      tank.roleSource == TankRoleSource.transmitterName;

  /// Whether [series] drops by at least
  /// [QualityThresholds.wrongTankMinTotalDropBar]: a breathed cylinder's.
  static bool _fallsEnough(List<QualityPressureSample> series) =>
      _totalDrop(series) >= QualityThresholds.wrongTankMinTotalDropBar;

  /// Sum of every pressure drop between consecutive samples.
  static double _totalDrop(List<QualityPressureSample> series) {
    var total = 0.0;
    for (var i = 1; i < series.length; i++) {
      final d = series[i - 1].bar - series[i].bar;
      if (d > 0) total += d;
    }
    return total;
  }

  static String? _serial(DiveTank tank) =>
      normalizeTransmitterSerial(tank.transmitterSerial);

  /// Whether a near-identical series on two tanks of one dive is a series
  /// copied onto a second cylinder, not one cylinder listed twice (issue
  /// #5608): the tanks share no transmitter, belong to one computer or carry
  /// two different transmitters (issue #5810), and differ in gas or in role.
  /// Two computers paired to one transmitter each log the cylinder on the
  /// gas and role they were set to, so tanks of different computers with no
  /// serials to tell them apart stay one cylinder listed twice whatever they
  /// say; one computer's two tanks, or two transmitters' tanks, that differ
  /// in gas or role are two cylinders.
  /// The detector raises the finding by it and the repair checks it again
  /// before it deletes, so a tank edited since the scan is left alone.
  ///
  /// A role tells cylinders apart only when a person or the registry set
  /// it: one read off a transmitter's name ([roleFromNameA], [roleFromNameB])
  /// is the guess the transmitter role check corrects. Back gas and twin
  /// set describe one back-mounted cylinder, so they are one role here.
  static bool holdsCopiedSeries({
    required String? computerIdA,
    required String? computerIdB,
    required String? serialA,
    required String? serialB,
    required GasMix mixA,
    required GasMix mixB,
    required TankRole roleA,
    required TankRole roleB,
    bool roleFromNameA = false,
    bool roleFromNameB = false,
  }) {
    final a = normalizeTransmitterSerial(serialA);
    final b = normalizeTransmitterSerial(serialB);
    final sameTransmitter = a != null && a == b;
    final twoTransmitters = a != null && b != null && !sameTransmitter;
    TankRole family(TankRole role) =>
        role == TankRole.twinSet ? TankRole.backGas : role;
    final differentRole =
        !roleFromNameA && !roleFromNameB && family(roleA) != family(roleB);
    return !sameTransmitter &&
        (computerIdA == computerIdB || twoTransmitters) &&
        (_differentGas(mixA, mixB) || differentRole);
  }

  /// Whether tanks [a] and [b], on two different transmitters, hold one
  /// reading copied onto the other (issue #5810: a second computer read the
  /// first side's transmitter of a sidemount pair, and its series sits on
  /// the other side). Two transmitters can read alike for real, both posts
  /// of a manifolded twin set or a diver balancing tightly, so the
  /// cylinders must differ in gas or role ([holdsCopiedSeries]) and one
  /// series must repeat the other to within
  /// [QualityThresholds.copiedAcrossTransmittersMeanDiffBar] over nearly
  /// all of it, and both must fall by at least
  /// [QualityThresholds.wrongTankMinTotalDropBar].
  static bool _copiedAcrossTransmitters(
    DiveTank a,
    DiveTank b,
    List<QualityPressureSample> seriesA,
    List<QualityPressureSample> seriesB,
  ) {
    if (!holdsCopiedSeries(
      computerIdA: a.computerId,
      computerIdB: b.computerId,
      serialA: a.transmitterSerial,
      serialB: b.transmitterSerial,
      mixA: a.gasMix,
      mixB: b.gasMix,
      roleA: a.role,
      roleB: b.role,
      roleFromNameA: a.roleSource == TankRoleSource.transmitterName,
      roleFromNameB: b.roleSource == TankRoleSource.transmitterName,
    )) {
      return false;
    }
    // Two bottles carried full and never breathed read flat at their fill
    // pressure, alike on two transmitters; only a falling curve is evidence
    // of a copy.
    if (!_fallsEnough(seriesA) || !_fallsEnough(seriesB)) return false;
    const exact = QualityThresholds.copiedAcrossTransmittersMeanDiffBar;
    return _repeats(seriesA, seriesB, maxMeanDiffBar: exact) ||
        _repeats(seriesB, seriesA, maxMeanDiffBar: exact);
  }

  /// Mixes more than half a percentage point apart in oxygen or helium: two
  /// fills, so two cylinders.
  static bool _differentGas(GasMix a, GasMix b) =>
      (a.o2 - b.o2).abs() > 0.5 || (a.he - b.he).abs() > 0.5;

  /// The cylinder of [a] and [b] whose recorded start and end pressure lie
  /// closer to [series]' first and last reading, by more than
  /// [QualityThresholds.copiedSeriesOwnerMarginBar]; null when the records
  /// do not tell them apart.
  static String? _ownerByRecord(
    DiveTank a,
    DiveTank b,
    List<QualityPressureSample> series,
  ) {
    if (series.isEmpty) return null;
    final ordered = _inTimeOrder(series);
    final first = ordered.first.bar;
    final last = ordered.last.bar;
    // Only the endpoints both cylinders record are compared: a cylinder
    // with fewer recorded values must not look closer for that alone.
    final useStart = a.startPressure != null && b.startPressure != null;
    final useEnd = a.endPressure != null && b.endPressure != null;
    if (!useStart && !useEnd) return null;
    double distance(DiveTank t) =>
        (useStart ? (t.startPressure! - first).abs() : 0) +
        (useEnd ? (t.endPressure! - last).abs() : 0);

    final da = distance(a);
    final db = distance(b);
    const margin = QualityThresholds.copiedSeriesOwnerMarginBar;
    if (da + margin < db) return a.id;
    if (db + margin < da) return b.id;
    return null;
  }

  /// The series in ascending time order. Stored series already are, so the
  /// common case returns the input itself rather than cloning and sorting
  /// it for every tank pair of every dive in a library scan.
  static List<QualityPressureSample> _inTimeOrder(
    List<QualityPressureSample> series,
  ) {
    for (var i = 1; i < series.length; i++) {
      if (series[i].t < series[i - 1].t) {
        return [...series]..sort((x, y) => x.t.compareTo(y.t));
      }
    }
    return series;
  }

  /// Whether [series] repeats [other]: the near-identical curve the twin
  /// check reports, over at least its sample count and over nearly all of
  /// [series], so a series of the cylinder's own that only starts at the
  /// same full pressure is no copy. The copied-series repair deletes only
  /// the series of a cylinder that pass this (issue #5608).
  static bool isCopyOf(
    List<QualityPressureSample> series,
    List<QualityPressureSample> other,
  ) => _repeats(
    series,
    other,
    maxMeanDiffBar: QualityThresholds.twinSeriesMeanDiffBar,
  );

  /// Whether the copied-series repair may delete [series] as a copy of
  /// [other]: [isCopyOf], held to the closer agreement the finding needs
  /// when the two cylinders carry different transmitters ([serial] and
  /// [otherSerial], issue #5810), so the repair never deletes what the
  /// finding would not have reported.
  static bool isRemovableCopy(
    List<QualityPressureSample> series,
    List<QualityPressureSample> other, {
    required String? serial,
    required String? otherSerial,
  }) {
    final a = normalizeTransmitterSerial(serial);
    final b = normalizeTransmitterSerial(otherSerial);
    if (a == null || b == null || a == b) return isCopyOf(series, other);
    // The finding's own test for two transmitters, falling curves included
    // ([_copiedAcrossTransmitters]).
    return _fallsEnough(series) &&
        _fallsEnough(other) &&
        _repeats(
          series,
          other,
          maxMeanDiffBar: QualityThresholds.copiedAcrossTransmittersMeanDiffBar,
        );
  }

  /// [isCopyOf] with the curves at most [maxMeanDiffBar] apart on average.
  static bool _repeats(
    List<QualityPressureSample> series,
    List<QualityPressureSample> other, {
    required double maxMeanDiffBar,
  }) {
    final agreement = _seriesAgreement(series, other);
    if (agreement == null) return false;
    return agreement.samples >= QualityThresholds.twinSeriesMinSamples &&
        agreement.samples >=
            series.length * QualityThresholds.copiedSeriesMinShare &&
        agreement.meanDiffBar < maxMeanDiffBar;
  }

  /// Mean absolute pressure difference between two series at their nearest
  /// samples, or null when they never come within the gap tolerance of each
  /// other. Both series are compared in time order with a single walk.
  static ({int samples, double meanDiffBar})? _seriesAgreement(
    List<QualityPressureSample> a,
    List<QualityPressureSample> b,
  ) {
    if (a.isEmpty || b.isEmpty) return null;
    final sortedA = _inTimeOrder(a);
    final sortedB = _inTimeOrder(b);
    const gap = QualityThresholds.twinSeriesMaxTimeGapSeconds;
    var n = 0;
    var sum = 0.0;
    var j = 0;
    for (final p in sortedA) {
      while (j + 1 < sortedB.length &&
          (sortedB[j + 1].t - p.t).abs() <= (sortedB[j].t - p.t).abs()) {
        j++;
      }
      final q = sortedB[j];
      if ((q.t - p.t).abs() > gap) continue;
      n++;
      sum += (p.bar - q.bar).abs();
    }
    if (n == 0) return null;
    return (samples: n, meanDiffBar: sum / n);
  }
}

/// A dive's open-circuit gas timelines, one per computer, each built once.
class _GasTimelines {
  _GasTimelines(this._ctx);

  final DiveQualityContext _ctx;

  /// Keyed by computer, with null for the switches that name none.
  final Map<String?, _GasTimeline?> _byComputer = {};

  _GasTimeline? _timelineOf(String? computer) =>
      _byComputer.putIfAbsent(computer, () => _build(computer));

  late final Set<String> _switchComputers = {
    for (final sw in _ctx.gasSwitches) ?sw.computerId,
  };

  /// The timelines that say when [tank] was breathed. When several computers
  /// logged it, one that never left its starting gas by its own switches (a
  /// backup the diver did not switch) says nothing about when the others did,
  /// so it counts only where no other timeline moves.
  List<_GasTimeline> of(DiveTank tank) {
    final all = [
      for (final computer in _recordersOf(tank)) ?_timelineOf(computer),
    ];
    final moving = [
      for (final timeline in all)
        if (timeline.leavesStart) timeline,
    ];
    return moving.isEmpty ? all : moving;
  }

  /// Whether any of [timelines] is on the cylinder [tankId] at [t] seconds.
  /// Only computers recording then are asked: one that started late or
  /// stopped early does not know. Where none was, the nearest gas each
  /// logged is all there is.
  static bool inUse(String tankId, int t, List<_GasTimeline> timelines) {
    final recording = timelines.where((timeline) => timeline.covers(t));
    return (recording.isEmpty ? timelines : recording).any(
      (timeline) => timeline.activeAt(t) == tankId,
    );
  }

  /// Whether the switches that name no computer are a recording of their own,
  /// not ones the diver added to a computer's: a source of the dive names no
  /// computer, or no switch names one. Read alone, added switches lack the
  /// computer's, and would leave the diver on one gas between them.
  late final bool _untaggedStandAlone =
      _switchComputers.isEmpty ||
      _ctx.sources.any((source) => source.computerId == null);

  /// The computers that logged [tank]: its own, the ones it is shared with,
  /// and any that started on it or switched to it, since the shared list can
  /// be missing (a dive merged before it was stored) or name a computer entry
  /// since merged into another. A cylinder no computer owns (hand-added, or
  /// from a file that names no computer) can be on any computer's timeline.
  /// It can be on the switches that name no computer (null) too, unless a
  /// computer switched to it: that computer's timeline holds them already.
  Set<String?> _recordersOf(DiveTank tank) => tank.computerId == null
      ? {
          if (_untaggedStandAlone &&
              !_switchComputers.any((computer) => _switchedTo(computer, tank)))
            null,
          ..._switchComputers,
        }
      : {
          tank.computerId,
          ...?tank.sharedComputerIds,
          for (final computer in _switchComputers)
            if (_switchedTo(computer, tank) ||
                _timelineOf(computer)?._startId == tank.id)
              computer,
        };

  /// Whether one of [computer]'s own switches names [tank].
  bool _switchedTo(String computer, DiveTank tank) => _ctx.gasSwitches.any(
    (sw) => sw.computerId == computer && sw.tankId == tank.id,
  );

  /// [computer]'s timeline, from its own switches and those that apply to
  /// every computer, or for null the latter alone. Its cylinders are the
  /// ones it is known to use, then any other it switched to: that order keeps
  /// its own back gas the one it starts on. A suit inflation bottle stays in
  /// the list whoever owns it, so that a switch to one is moved onto a
  /// breathing cylinder [computer] uses, or dropped (issue #4243).
  _GasTimeline? _build(String? computer) => _GasTimeline.from(
    computer: computer,
    tanks: computer == null
        ? _ctx.tanks
        : [
            for (final t in _ctx.tanks)
              if (t.isUsedBy(computer) || !t.role.isBreathingGas) t,
            for (final t in _ctx.tanks)
              if (!t.isUsedBy(computer) &&
                  t.role.isBreathingGas &&
                  _switchedTo(computer, t))
                t,
          ],
    switches: [
      for (final sw in _ctx.gasSwitches)
        if (computer == null ? sw.computerId == null : sw.appliesTo(computer))
          sw,
    ],
    diveTanks: _ctx.tanks,
    diveStart: _startOf(computer),
    recorded: _recordedBy(computer),
  );

  /// When [computer] began recording, on the dive's clock. One that woke
  /// later than the primary logs its starting gas then, and read against the
  /// primary's start that would look like a switch.
  int _startOf(String? computer) {
    final primary = _ctx.primarySamples.firstOrNull?.t ?? 0;
    final starts = [
      for (final source in _ctx.sources)
        if (source.computerId == computer)
          _ctx.sourceSamples[source.id]?.firstOrNull?.t ?? primary,
    ];
    return starts.minOrNull ?? primary;
  }

  /// The spans [computer] recorded, on the dive's clock, one per source.
  /// Empty when the samples of any of its sources are not known.
  List<({int from, int to})> _recordedBy(String? computer) {
    final spans = <({int from, int to})>[];
    for (final source in _ctx.sources) {
      if (source.computerId != computer) continue;
      final samples = source.isPrimary
          ? _ctx.primarySamples
          : _ctx.sourceSamples[source.id] ?? const [];
      if (samples.isEmpty) return const [];
      spans.add((from: samples.first.t, to: samples.last.t));
    }
    return spans;
  }
}

/// The cylinder one computer was on at each moment.
class _GasTimeline {
  const _GasTimeline._(
    this._computer,
    this._startId,
    this._switches,
    this._recorded,
  );

  /// The computer whose timeline this is, or null for the switches that name
  /// none.
  final String? _computer;
  final String _startId;
  final List<GasSwitch> _switches;

  /// The spans the computer recorded, empty when they are not known.
  final List<({int from, int to})> _recorded;

  /// The timeline [switches] describe over [tanks]. Null when there are none:
  /// nothing then says when a cylinder was breathed. The back gas by role
  /// starts it, not whichever cylinder sorts first (issue #5607). When
  /// [tanks] hold only cylinders carried for part of the dive, the back gas
  /// was logged by another computer, so the start is read from [diveTanks]:
  /// a stage is not breathed from the surface unless a switch says so. For
  /// the same reason a sidemount cylinder goes ahead of a stage or deco
  /// cylinder listed before it.
  static _GasTimeline? from({
    required String? computer,
    required List<DiveTank> tanks,
    required List<GasSwitch> switches,
    required List<DiveTank> diveTanks,
    required int diveStart,
    required List<({int from, int to})> recorded,
  }) {
    final breathed = breathingRawGasSwitches(switches, tanks);
    if (breathed.isEmpty) return null;
    bool isBottomGas(DiveTank tank) =>
        tank.role.isBottomGas && !isLoopTankRole(tank.role.name);
    final candidates = tanks.any((t) => t.role.isBottomGas) ? tanks : diveTanks;
    final start = startingTankOf(
      tanks: [
        ...candidates.where(isBottomGas),
        ...candidates.whereNot(isBottomGas),
      ],
      switches: breathed,
      diveStart: diveStart,
    );
    if (start == null) return null;
    return _GasTimeline._(
      computer,
      start.id,
      breathed.sortedBy<num>((sw) => sw.timestamp),
      recorded,
    );
  }

  /// Whether the computer's own switches move off the starting cylinder. One
  /// the diver added, naming no computer, does not show that it was switched.
  bool get leavesStart => _switches.any(
    (sw) => sw.computerId == _computer && sw.tankId != _startId,
  );

  /// Whether the computer was recording at [t] seconds, or may have been.
  bool covers(int t) =>
      _recorded.isEmpty ||
      _recorded.any((span) => span.from <= t && t <= span.to);

  /// The cylinder breathed at [t] seconds.
  String activeAt(int t) {
    var id = _startId;
    for (final sw in _switches) {
      if (sw.timestamp > t) break;
      id = sw.tankId;
    }
    return id;
  }
}
