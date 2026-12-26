import 'dart:math' as math;

import 'package:equatable/equatable.dart';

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
  /// bar is worth.
  final GasMix gasMix;

  /// Whether the logbook has it as a cylinder that gave no gas, so its gaps
  /// are not missing figures. Any edit makes it one that has to be complete.
  final bool idle;

  const RmvCylinder({
    this.volumeLiters,
    this.workingPressureBar,
    this.startBar,
    this.endBar,
    this.ratedCuft,
    this.gasMix = const GasMix(),
    this.idle = false,
  });

  /// The gas used from it in liters at 1 bar, by the rule a logged dive's
  /// cylinders follow. Null when it adds nothing.
  double? litersUsed(GasModel model) => breathedLiters(
    volume: volumeLiters,
    start: startBar,
    end: endBar,
    gasMix: gasMix,
    model: model,
  );

  /// Whether a figure is still missing. Counting such a cylinder as unused
  /// would give an RMV that is too low.
  bool get isIncomplete =>
      !idle && (volumeLiters == null || startBar == null || endBar == null);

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
  );

  RmvCylinder withPressures({required double? start, required double? end}) =>
      RmvCylinder(
        volumeLiters: volumeLiters,
        workingPressureBar: workingPressureBar,
        startBar: start,
        endBar: end,
        ratedCuft: ratedCuft,
        gasMix: gasMix,
      );

  @override
  List<Object?> get props => [
    volumeLiters,
    workingPressureBar,
    startBar,
    endBar,
    ratedCuft,
    gasMix,
    idle,
  ];
}

/// Why a logged dive has no RMV at all, whatever figures are filled in.
enum RmvBlock {
  /// The diver breathes from the loop, not from the cylinders (issue #3673).
  rebreather,

  /// A cylinder's pressure is not the gas used, an Avelo Hydrotank (issue
  /// #4657).
  unmeasuredCylinder,
}

/// Everything an RMV is worked out from.
class RmvInputs extends Equatable {
  final List<RmvCylinder> cylinders;

  /// Which of [cylinders] the SAC is given in bar of.
  final int referenceIndex;
  final double? minutes;
  final double? avgDepthMeters;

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
    this.environment = const DiveEnvironment(),
    this.surfaceTimeLeftOut = false,
    this.block,
  }) : assert(cylinders.isNotEmpty),
       cylinders = List.unmodifiable(cylinders);

  /// The figures of [dive], as its detail page reads them: only the breathed
  /// cylinders, a missing size borrowed from the matched partner, and the
  /// time and depth of [Dive.rmvBasis], which leave surface time out.
  factory RmvInputs.fromDive(Dive dive) {
    if (dive.isRebreather) return RmvInputs(block: RmvBlock.rebreather);
    final breathing = dive.breathingTanks;
    if (breathesUnmeasuredTank(breathing)) {
      return RmvInputs(block: RmvBlock.unmeasuredCylinder);
    }
    final basis = dive.rmvBasis;
    final runtimeSeconds = dive.measuredRuntime?.inSeconds ?? 0;
    final underwater = dive.gasUse;
    // A dive missing a figure the rate needs still fills in the others: from
    // its profile, whose time leaves the surface out, else as logged.
    final seconds =
        underwater != null && underwater.seconds > 0 && runtimeSeconds > 0
        ? math.min(underwater.seconds, runtimeSeconds)
        : runtimeSeconds;
    final loggedDepth = underwater?.avgDepth ?? dive.avgDepth;
    // Entered surface minutes count at 0 m, as in [Dive.rmvBasis]. They need
    // a depth to be weighed against.
    final total = loggedDepth != null && seconds > 0
        ? seconds + dive.rmvSurfaceSeconds
        : seconds;
    final minutes = basis?.minutes ?? (total > 0 ? total / 60 : null);
    final depth =
        basis?.avgDepth ??
        (loggedDepth != null && total > 0
            ? loggedDepth * seconds / total
            : loggedDepth);
    final reference = dive.sacReferenceTank;
    return RmvInputs(
      cylinders: breathing.isEmpty
          ? const [RmvCylinder()]
          : [for (final tank in breathing) _loggedCylinder(tank, breathing)],
      referenceIndex: reference == null
          ? 0
          : breathing.indexWhere((t) => identical(t, reference)).clamp(0, 1000),
      minutes: minutes,
      avgDepthMeters: depth != null && depth > 0 ? depth : null,
      surfaceTimeLeftOut:
          underwater != null && underwater.seconds < runtimeSeconds,
      environment: dive.environment,
    );
  }

  static RmvCylinder _loggedCylinder(DiveTank tank, List<DiveTank> breathing) {
    bool fell(DiveTank t) =>
        t.startPressure != null &&
        t.endPressure != null &&
        t.startPressure! > t.endPressure!;
    RmvCylinder cylinder({required bool idle}) => RmvCylinder(
      volumeLiters: consumptionVolume(tank, breathing),
      workingPressureBar: tank.workingPressure,
      startBar: tank.startPressure,
      endBar: tank.endPressure,
      gasMix: tank.gasMix,
      idle: idle,
    );
    final logged = cylinder(idle: false);
    // The detail page passes over a cylinder with gaps beside one that gave
    // gas. While no cylinder has every figure, one whose pressure fell has to
    // be completed: it gave gas that only lacks a size.
    final anotherGave = breathing.any(
      (t) => fell(t) && consumptionVolume(t, breathing) != null,
    );
    return cylinder(
      idle:
          logged.isIncomplete &&
          (anotherGave || (!fell(tank) && breathing.any(fell))),
    );
  }

  RmvInputs withCylinder(int index, RmvCylinder cylinder) => _with(
    cylinders: [
      for (var i = 0; i < cylinders.length; i++)
        i == index ? cylinder : cylinders[i],
    ],
  );

  RmvInputs withMinutes(double? value) =>
      _with(minutes: value, keepMinutes: false);

  RmvInputs withAvgDepth(double? meters) =>
      _with(avgDepthMeters: meters, keepDepth: false);

  RmvInputs _with({
    List<RmvCylinder>? cylinders,
    double? minutes,
    bool keepMinutes = true,
    double? avgDepthMeters,
    bool keepDepth = true,
  }) => RmvInputs(
    cylinders: cylinders ?? this.cylinders,
    referenceIndex: referenceIndex,
    minutes: keepMinutes ? this.minutes : minutes,
    avgDepthMeters: keepDepth ? this.avgDepthMeters : avgDepthMeters,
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
  return RmvResult(
    litersUsed: liters,
    minutes: minutes,
    ambientBar: ambient,
    rmvLitersPerMin: liters / minutes / ambient,
    sacBarPerMin: drop == null ? null : drop / minutes / ambient,
  );
}

/// The pressure drop of every cylinder in bar of the reference one, each
/// converted by its size, as `referencePressureDrop` does for a dive.
double? _referenceDrop(RmvInputs inputs) {
  final reference = inputs.cylinders[inputs.referenceIndex];
  final referenceVolume = reference.volumeLiters;
  final start = reference.startBar;
  final end = reference.endBar;
  if (referenceVolume == null || start == null || end == null) return null;
  var total = 0.0;
  for (final c in inputs.cylinders) {
    final volume = c.volumeLiters;
    final from = c.startBar;
    final to = c.endBar;
    if (volume == null || from == null || to == null || from <= to) continue;
    total += (from - to) * volume / referenceVolume;
  }
  return total > 0 ? total : null;
}
