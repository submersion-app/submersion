import 'dart:math' as math;

import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';

/// One cylinder of an RMV calculation, in canonical units (liters, bar). A
/// null figure is one the diver has not given yet.
class RmvCylinder extends Equatable {
  /// The water volume.
  final double? volumeLiters;

  /// The rated pressure, which sizes the cylinder in cubic feet. It has no
  /// part in the calculation.
  final double? workingPressureBar;
  final double? startBar;
  final double? endBar;

  /// The rated capacity in cubic feet, when the diver typed it: the size
  /// then follows the working pressure. Null when the water volume is what is
  /// known, as it is for a logged cylinder.
  final double? ratedCuft;

  /// The gas in the cylinder: under the real gas model it decides how much a
  /// bar is worth. Null for a typed cylinder, which counts as air.
  final GasMix? gasMix;

  /// The figures the logbook has for a cylinder that gave no gas; null for
  /// every other cylinder. See [idle].
  final RmvFigures? unusedFigures;

  /// Whether it is a matched pair with the cylinder the SAC is given in bar of
  /// (`isMatchedPair`), so their bars count alike while a size is unknown.
  final bool pairsWithReference;

  /// The logged cylinder behind it, which has the minutes the diver entered
  /// for breathing it at the surface. Null for a typed cylinder.
  final DiveTank? loggedTank;

  const RmvCylinder({
    this.volumeLiters,
    this.workingPressureBar,
    this.startBar,
    this.endBar,
    this.ratedCuft,
    this.gasMix,
    this.unusedFigures,
    this.pairsWithReference = false,
    this.loggedTank,
  });

  RmvFigures get _figures =>
      (volumeLiters: volumeLiters, startBar: startBar, endBar: endBar);

  /// Whether this is an unused cylinder as the logbook has it, so its gaps are
  /// not missing figures. An edit makes it one that has to be complete, until
  /// the logged figures are back.
  bool get idle {
    final unused = unusedFigures;
    if (unused == null) return false;
    final now = _figures;
    return _sameFigure(now.volumeLiters, unused.volumeLiters) &&
        _sameFigure(now.startBar, unused.startBar) &&
        _sameFigure(now.endBar, unused.endBar);
  }

  /// A figure typed back differs by what its field rounds away: half of
  /// 0.1 L, 0.1 bar or 1 psi.
  static bool _sameFigure(double? a, double? b) =>
      a == b || (a != null && b != null && (a - b).abs() < 0.051);

  /// The gas used from it in liters at 1 bar, by the rule a logged dive's
  /// cylinders follow. Null when it adds nothing.
  double? litersUsed(GasModel model) => breathedLiters(
    volume: volumeLiters,
    start: startBar,
    end: endBar,
    gasMix: gasMix ?? const GasMix(),
    model: model,
  );

  /// Whether a figure is still missing. Counting such a cylinder as unused
  /// would give an RMV that is too low.
  bool get isIncomplete =>
      !idle && (volumeLiters == null || startBar == null || endBar == null);

  bool get _fell {
    final start = startBar;
    final end = endBar;
    return start != null && end != null && start > end;
  }

  /// Whether its gas is part of the RMV, or will be once it is complete.
  bool get _countsForRmv =>
      isIncomplete || (_fell && volumeLiters != null && volumeLiters! > 0);

  RmvCylinder withSize({
    required double? volumeLiters,
    required double? workingPressureBar,
    double? ratedCuft,
  }) => RmvCylinder(
    volumeLiters: volumeLiters,
    workingPressureBar: workingPressureBar,
    startBar: startBar,
    endBar: endBar,
    ratedCuft: ratedCuft,
    gasMix: gasMix,
    unusedFigures: unusedFigures,
    pairsWithReference: pairsWithReference,
    loggedTank: loggedTank,
  );

  RmvCylinder withPressures({required double? start, required double? end}) =>
      RmvCylinder(
        volumeLiters: volumeLiters,
        workingPressureBar: workingPressureBar,
        startBar: start,
        endBar: end,
        ratedCuft: ratedCuft,
        gasMix: gasMix,
        unusedFigures: unusedFigures,
        pairsWithReference: pairsWithReference,
        loggedTank: loggedTank,
      );

  @override
  List<Object?> get props => [
    volumeLiters,
    workingPressureBar,
    startBar,
    endBar,
    ratedCuft,
    gasMix,
    unusedFigures,
    pairsWithReference,
    loggedTank,
  ];
}

/// What decides whether a cylinder gave gas, in liters and bar.
typedef RmvFigures = ({double? volumeLiters, double? startBar, double? endBar});

/// The time under water of a logged dive and its average depth in meters.
typedef RmvUnderwater = ({int seconds, double avgDepth});

/// Why a logged dive has no RMV at all, whatever figures are filled in.
enum RmvBlock {
  /// The diver breathes from the loop, not from the cylinders (issue #3673).
  rebreather,

  /// A cylinder's pressure is not the gas used, an Avelo Hydrotank (issue
  /// #4657).
  unmeasuredCylinder,

  /// The gas came down a hose, which has no pressure to read (issue #5753).
  surfaceSupply,
}

/// Everything an RMV is worked out from.
class RmvInputs extends Equatable {
  final List<RmvCylinder> cylinders;

  /// Which of [cylinders] the SAC is given in bar of.
  final int referenceIndex;
  final double? minutes;
  final double? avgDepthMeters;

  /// What [minutes] and [avgDepthMeters] were worked out from, together with
  /// the surface minutes of the cylinders that count. It lets the two follow
  /// a cylinder that starts or stops counting. Null without a dive, and once
  /// the diver typed a time or depth of their own.
  final RmvUnderwater? underwater;

  /// The surface pressure and water the depth is turned into a pressure with.
  final DiveEnvironment environment;

  /// Whether the time and depth came from a dive whose log holds time at the
  /// surface, which they leave out.
  final bool surfaceTimeLeftOut;

  /// Set when the chosen dive has no RMV.
  final RmvBlock? block;

  RmvInputs({
    List<RmvCylinder> cylinders = const [RmvCylinder()],
    this.referenceIndex = 0,
    this.minutes,
    this.avgDepthMeters,
    this.underwater,
    this.environment = const DiveEnvironment(),
    this.surfaceTimeLeftOut = false,
    this.block,
  }) : assert(cylinders.isNotEmpty),
       cylinders = List.unmodifiable(cylinders);

  /// Whether a cylinder was typed without its gas and so counts as air, which
  /// the real gas model prices differently from trimix.
  bool get countsAsAir => cylinders.any((c) => c.gasMix == null);

  /// The figures of [dive], as its detail page reads them: only the breathed
  /// cylinders, a missing size borrowed from the matched partner, and the
  /// time and depth of [Dive.rmvFor], which leave surface time out.
  factory RmvInputs.fromDive(Dive dive) {
    if (dive.isRebreather) return RmvInputs(block: RmvBlock.rebreather);
    final breathing = dive.breathingTanks;
    if (breathesUnmeasuredTank(breathing)) {
      return RmvInputs(
        block: breathing.any((t) => t.role == TankRole.hydrotank)
            ? RmvBlock.unmeasuredCylinder
            : RmvBlock.surfaceSupply,
      );
    }
    final runtimeSeconds = dive.measuredRuntime?.inSeconds ?? 0;
    final underwater = dive.gasUse;
    // A dive missing a figure the rate needs still fills in the others: from
    // its profile, whose time leaves the surface out, else as logged.
    final seconds =
        underwater != null && underwater.seconds > 0 && runtimeSeconds > 0
        ? math.min(underwater.seconds, runtimeSeconds)
        : runtimeSeconds;
    final loggedDepth = underwater?.avgDepth ?? dive.avgDepth;
    final depth = loggedDepth != null && loggedDepth > 0 ? loggedDepth : null;
    final reference = dive.sacReferenceTank;
    final cylinders = breathing.isEmpty
        ? const [RmvCylinder()]
        : [
            for (final tank in breathing)
              _loggedCylinder(tank, breathing, reference),
          ];
    // Entered surface minutes count at 0 m, so they need a depth to be weighed
    // against.
    final RmvUnderwater? logged = depth != null && seconds > 0
        ? (seconds: seconds, avgDepth: depth)
        : null;
    final basis = _rmvBasis(logged, cylinders);
    return RmvInputs(
      cylinders: cylinders,
      referenceIndex: reference == null
          ? 0
          : breathing.indexWhere((t) => identical(t, reference)).clamp(0, 1000),
      minutes: basis?.minutes ?? (seconds > 0 ? seconds / 60 : null),
      avgDepthMeters: basis?.avgDepth ?? depth,
      underwater: logged,
      surfaceTimeLeftOut:
          underwater != null && underwater.seconds < runtimeSeconds,
      environment: dive.environment,
    );
  }

  static RmvCylinder _loggedCylinder(
    DiveTank tank,
    List<DiveTank> breathing,
    DiveTank? reference,
  ) {
    bool fell(DiveTank t) =>
        t.startPressure != null &&
        t.endPressure != null &&
        t.startPressure! > t.endPressure!;
    final rating = tank.workingPressure;
    RmvCylinder cylinder({RmvFigures? unusedFigures}) => RmvCylinder(
      volumeLiters: consumptionVolume(tank, breathing),
      // Some imports store 0 for a rating the file did not have.
      workingPressureBar: rating != null && rating > 0 ? rating : null,
      startBar: tank.startPressure,
      endBar: tank.endPressure,
      gasMix: tank.gasMix,
      unusedFigures: unusedFigures,
      pairsWithReference: reference != null && isMatchedPair(tank, reference),
      loggedTank: tank,
    );
    final logged = cylinder();
    // The detail page passes over a cylinder with gaps beside one that gave
    // gas. While no cylinder has every figure, one whose pressure fell has to
    // be completed: it gave gas that only lacks a size.
    final anotherGave = breathing.any(
      (t) => fell(t) && consumptionVolume(t, breathing) != null,
    );
    final unused =
        logged.isIncomplete &&
        (anotherGave || (!fell(tank) && breathing.any(fell)));
    return unused ? cylinder(unusedFigures: logged._figures) : logged;
  }

  /// [underwater] with the surface minutes the diver entered on those of
  /// [cylinders] that [counts] says add gas to the rate, as [Dive] counts them:
  /// a matched pair's shared time once, and none for a cylinder a transmitter
  /// logged, whose last reading holds none of that gas.
  static ({double minutes, double avgDepth})? _basis(
    RmvUnderwater? underwater,
    List<RmvCylinder> cylinders,
    bool Function(RmvCylinder cylinder) counts,
  ) {
    if (underwater == null) return null;
    final byTank = Map<DiveTank, RmvCylinder>.identity();
    for (final cylinder in cylinders) {
      final tank = cylinder.loggedTank;
      if (tank == null || tank.hasPressureSeries) continue;
      if (cylinder._fell || cylinder.isIncomplete) byTank[tank] = cylinder;
    }
    return rateBasis(
      seconds: underwater.seconds,
      avgDepth: underwater.avgDepth,
      surfaceSeconds: enteredSurfaceSeconds(
        byTank.keys.toList(),
        contributes: (tank) => counts(byTank[tank]!),
      ),
    );
  }

  static ({double minutes, double avgDepth})? _rmvBasis(
    RmvUnderwater? underwater,
    List<RmvCylinder> cylinders,
  ) => _basis(underwater, cylinders, (c) => c._countsForRmv);

  /// The time and depth the SAC divides by. It sums the cylinders that relate
  /// to the reference one, which need not be those of the RMV: back gas without
  /// a size gives a SAC and no RMV. Null once [underwater] is, and both rates
  /// then divide by [minutes] and [avgDepthMeters].
  ({double minutes, double avgDepth})? get _sacBasis => _basis(
    underwater,
    cylinders,
    (c) => _barsPerReferenceBar(c, cylinders[referenceIndex]) != null,
  );

  /// Time and depth follow, when the edit changes which surface minutes count.
  RmvInputs withCylinder(int index, RmvCylinder cylinder) {
    final edited = [
      for (var i = 0; i < cylinders.length; i++)
        i == index ? cylinder : cylinders[i],
    ];
    final basis = _rmvBasis(underwater, edited);
    return _with(
      cylinders: edited,
      minutes: basis?.minutes ?? minutes,
      avgDepthMeters: basis?.avgDepth ?? avgDepthMeters,
      underwater: underwater,
    );
  }

  RmvInputs withMinutes(double? value) =>
      _with(minutes: value, avgDepthMeters: avgDepthMeters);

  RmvInputs withAvgDepth(double? meters) =>
      _with(minutes: minutes, avgDepthMeters: meters);

  RmvInputs _with({
    List<RmvCylinder>? cylinders,
    required double? minutes,
    required double? avgDepthMeters,
    RmvUnderwater? underwater,
  }) => RmvInputs(
    cylinders: cylinders ?? this.cylinders,
    referenceIndex: referenceIndex,
    minutes: minutes,
    avgDepthMeters: avgDepthMeters,
    underwater: underwater,
    environment: environment,
    surfaceTimeLeftOut: surfaceTimeLeftOut,
    block: block,
  );

  @override
  List<Object?> get props => [
    cylinders,
    referenceIndex,
    minutes,
    avgDepthMeters,
    underwater,
    environment,
    surfaceTimeLeftOut,
    block,
  ];
}

/// What the inputs come to.
sealed class RmvOutcome {
  const RmvOutcome();
}

/// The chosen dive has no RMV.
final class RmvBlocked extends RmvOutcome {
  const RmvBlocked(this.reason);

  final RmvBlock reason;
}

/// A figure is still missing.
final class RmvIncomplete extends RmvOutcome {
  const RmvIncomplete();
}

/// Every pressure is given, but none falls: start and end may be swapped.
final class RmvPressureNotFalling extends RmvOutcome {
  const RmvPressureNotFalling();
}

/// The rates, with the steps that lead to them.
final class RmvResult extends RmvOutcome {
  const RmvResult({
    required this.litersUsed,
    required this.minutes,
    required this.ambientBar,
    required this.rmvLitersPerMin,
    required this.sacBarPerMin,
  });

  final double litersUsed;
  final double minutes;

  /// Absolute pressure at the average depth.
  final double ambientBar;
  final double rmvLitersPerMin;

  /// In bar of the reference cylinder. Null when nothing says how much that
  /// cylinder gave.
  final double? sacBarPerMin;
}

/// Works out the RMV: the gas used, divided by the time and by the pressure
/// at the average depth. For the untouched figures of a logged dive this is
/// `Dive.rmvFor`.
RmvOutcome computeRmv(RmvInputs inputs, GasModel model) {
  final block = inputs.block;
  if (block != null) return RmvBlocked(block);

  if (inputs.cylinders.any((c) => c.isIncomplete)) return const RmvIncomplete();

  var liters = 0.0;
  for (final cylinder in inputs.cylinders) {
    liters += cylinder.litersUsed(model) ?? 0;
  }
  if (liters <= 0) {
    // Every cylinder that counts has its figures by now.
    final oneFalls = inputs.cylinders.any(
      (c) => !c.idle && (c.startBar ?? 0) > (c.endBar ?? 0),
    );
    return oneFalls ? const RmvIncomplete() : const RmvPressureNotFalling();
  }

  final minutes = inputs.minutes;
  final depth = inputs.avgDepthMeters;
  if (minutes == null || minutes <= 0 || depth == null) {
    return const RmvIncomplete();
  }

  final ambient = inputs.environment.pressureAtDepth(depth);
  final drop = _referenceDrop(inputs);
  final (minutes: sacMinutes, avgDepth: sacDepth) =
      inputs._sacBasis ?? (minutes: minutes, avgDepth: depth);
  return RmvResult(
    litersUsed: liters,
    minutes: minutes,
    ambientBar: ambient,
    rmvLitersPerMin: liters / minutes / ambient,
    sacBarPerMin: drop == null
        ? null
        : drop / sacMinutes / inputs.environment.pressureAtDepth(sacDepth),
  );
}

/// The pressure drop of every cylinder in bar of the reference one, as
/// `referencePressureDrop` has it for a dive: the reference's own drop needs no
/// size, and another cylinder is converted by the two sizes, or bar for bar in
/// a matched pair. One that cannot be related to the reference adds nothing.
double? _referenceDrop(RmvInputs inputs) {
  final reference = inputs.cylinders[inputs.referenceIndex];
  if (reference.startBar == null || reference.endBar == null) return null;
  var total = 0.0;
  for (final c in inputs.cylinders) {
    if (!c._fell) continue;
    final ratio = _barsPerReferenceBar(c, reference);
    if (ratio != null) total += (c.startBar! - c.endBar!) * ratio;
  }
  return total > 0 ? total : null;
}

double? _barsPerReferenceBar(RmvCylinder cylinder, RmvCylinder reference) {
  if (identical(cylinder, reference)) return 1;
  final volume = cylinder.volumeLiters;
  final referenceVolume = reference.volumeLiters;
  if (volume != null && referenceVolume != null) {
    return volume / referenceVolume;
  }
  return cylinder.pairsWithReference ? 1 : null;
}
