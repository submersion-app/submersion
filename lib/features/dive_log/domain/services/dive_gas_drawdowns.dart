/// Every breathing cylinder's drawdown on one dive, so any stretch of the
/// dive can be asked how much gas it took (issue #5308).
///
/// The segment card's 5-minute columns, its phase and gas rows, the
/// profile's consumption curve and a range selected on the chart all read
/// the same split of the cylinders' logged drops, over the same underwater
/// time, so their parts add up to the dive's own gas used and its average is
/// the dive's own rate. Pure: no Flutter, no database.
library;

import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/utils/gas_compressibility.dart';
import 'package:submersion/core/utils/time_weighted_mean.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/services/breathing_gas_switches.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_drawdown.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_usage.dart';
import 'package:submersion/features/dive_log/domain/services/dive_surface_breathing.dart';
import 'package:submersion/features/dive_log/domain/services/gas_use_window.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';
import 'package:submersion/features/dive_log/domain/services/tank_pressure_lookup.dart';
import 'package:submersion/features/dive_log/domain/services/tank_usage_range.dart';

/// The gas a stretch of the dive took and what a rate over it divides by.
typedef StretchGas = ({
  /// Gas in bar of the reference cylinder (see `sacReferenceTankOf`): what
  /// the pressure lane reads. A cylinder that cannot be related to it adds
  /// nothing, as the dive's own SAC leaves it out.
  double referenceBar,

  /// Gas in litres at 1 bar under the gas model; null when a cylinder that
  /// gave gas in the stretch has no known size.
  double? liters,

  /// Underwater seconds of the stretch, the time a rate divides by.
  int breathingSeconds,

  /// Time-weighted depth over those seconds, in metres.
  double avgDepth,

  /// Ambient pressure at [avgDepth], in bar.
  double ambientBar,
});

/// One cylinder's drawdown with what converts its bar.
typedef _Cylinder = ({
  DiveTank tank,
  CylinderDrawdown drawdown,

  /// The cylinder's litres under the gas model over its whole drop, per bar
  /// of it: every stretch's bar converts at this one figure, as the segment
  /// card converts it, so a steady breather reads a steady rate under real
  /// gas too. Read at each stretch's own pressures instead, Z would make the
  /// rate climb through the dive with no change in breathing. Null without a
  /// size.
  double? litersPerBar,
  double? referenceRatio,

  /// Whether a switch (or the dive's only cylinder) says when it was
  /// breathed. One that nothing places is laid over the whole dive for the
  /// dive's totals, but is never charged a stretch of its own.
  bool placed,
});

class DiveGasDrawdowns {
  final List<DiveProfilePoint> profile;
  final DiveEnvironment environment;
  final GasModel gasModel;

  /// The underwater stretches of the recording (the gas-use window less its
  /// gaps), in time order.
  final List<GasUseInterval> intervals;

  /// The recording second the dive's measured runtime ends at, counted in
  /// underwater time from the window's start; null when no runtime caps the
  /// dive. A breakdown's stretches end here, as the gas they carry does.
  final int? capSeconds;

  final List<_Cylinder> _cylinders;

  DiveGasDrawdowns._({
    required this.profile,
    required this.environment,
    required this.gasModel,
    required this.intervals,
    required this.capSeconds,
    required List<_Cylinder> cylinders,
  }) : _cylinders = cylinders;

  /// The drawdowns of [tanks] over [profile]. [onLoop] is a rebreather
  /// dive, where a cylinder's windows are its bailout periods.
  /// [runtimeSeconds], the dive's measured runtime, caps the underwater time
  /// from the window's start, as `Dive.sac` and the Cylinders card cap it (a
  /// runtime shortened by hand); null leaves the profile's own end.
  factory DiveGasDrawdowns.of({
    required List<DiveProfilePoint> profile,
    required List<DiveTank> tanks,
    required List<GasSwitchWithTank>? gasSwitches,
    required Map<String, List<TankPressurePoint>>? tankPressures,
    required DiveEnvironment environment,
    required GasModel gasModel,
    bool onLoop = false,
    int? runtimeSeconds,
  }) {
    final switches = gasSwitches == null
        ? null
        : breathingGasSwitches(gasSwitches, tanks);
    final resolved = resolveTankPressureSeries(tanks, tankPressures);
    final window = profile.length < 2
        ? null
        : diveGasUseWindow(
            profile: profile,
            tanks: tanks,
            switches: [
              for (final sw in switches ?? const <GasSwitchWithTank>[])
                (
                  tankId: sw.gasSwitch.tankId,
                  timestamp: sw.gasSwitch.timestamp,
                ),
            ],
            tankPressures: tankPressures,
          ).window;
    final cap = window == null || runtimeSeconds == null || runtimeSeconds <= 0
        ? null
        : window.endAfterUnderwater(runtimeSeconds);
    final intervals = [
      for (final i in window?.intervals ?? const <GasUseInterval>[])
        if (cap == null || i.start < cap)
          (start: i.start, end: cap == null || i.end < cap ? i.end : cap),
    ];
    final breathing = breathingTanks(tanks);
    final reference = sacReferenceTankOf(tanks);
    final diveEnd =
        runtimeSeconds ?? (profile.isEmpty ? 0 : profile.last.timestamp);

    final cylinders = <_Cylinder>[];
    // A cylinder whose pressure is not the gas used (an Avelo Hydrotank,
    // issue #4657) leaves every stretch's gas unknown.
    if (window != null && !breathesUnmeasuredTank(tanks)) {
      for (final tank in breathing) {
        if (!tank.role.pressureMeasuresGasUse) continue;
        final series = resolved[tank.id];
        final (start, end) = resolvedTankPressures(tank, series);
        if (start == null || end == null) continue;
        final usage = onLoop
            ? null
            : cylinderUsage(
                tank: tank,
                tanks: tanks,
                profile: profile,
                gasSwitches: switches,
                diveEnd: diveEnd,
                gasUse: window,
              );
        final windows = onLoop
            ? tankUsageWindows(
                tank: tank,
                gasSwitches: switches,
                diveStart: window.startSeconds,
                diveEnd: window.endSeconds,
                tanks: tanks,
                onLoop: true,
              ).without(window.gaps)
            // A cylinder with no switch to say when it was breathed still
            // gave its gas, and the dive's own RMV counts it over the whole
            // dive.
            : usage?.windows ?? intervals;
        final drawdown = cylinderDrawdown(
          startBar: start,
          endBar: end,
          windows: windows,
          profile: profile,
          environment: environment,
          series: series,
        );
        if (drawdown == null) continue;
        final volume = consumptionVolume(tank, tanks);
        cylinders.add((
          tank: tank,
          drawdown: drawdown,
          litersPerBar: volume == null
              ? null
              : drawdown.totalDrop > 0
              ? gasVolumeBetween(
                      tankSizeLiters: volume,
                      startBar: drawdown.startBar,
                      endBar: drawdown.endBar,
                      o2Percent: tank.gasMix.o2,
                      hePercent: tank.gasMix.he,
                      model: gasModel,
                    ) /
                    drawdown.totalDrop
              : volume,
          referenceRatio: reference == null
              ? null
              : referenceBarsPerBar(tank, reference, tanks),
          // A falling series is direct evidence the cylinder was on the
          // regulator, whatever a stale switch failed to say.
          placed: onLoop || usage != null || drawdown.seriesCoverage > 0,
        ));
      }
    }

    return DiveGasDrawdowns._(
      profile: profile,
      environment: environment,
      gasModel: gasModel,
      intervals: intervals,
      capSeconds: cap,
      cylinders: cylinders,
    );
  }

  /// Whether any cylinder has a drawdown to read.
  bool get isEmpty => _cylinders.isEmpty;

  /// Whether a switch, the dive's only cylinder or a falling series says
  /// when the cylinder with [tankId] was breathed, so a stretch can be
  /// charged to it alone.
  bool isPlaced(String tankId) =>
      _cylinders.any((c) => c.tank.id == tankId && c.placed);

  /// The ids of the cylinders that gave gas or were breathed from [from] to
  /// [to], in the dive's order. A cylinder nothing places is laid over the
  /// whole dive, so it is in every stretch it drew gas in, and a stretch it
  /// shares with another is counted as theirs together.
  List<String> breathedBetween(int from, int to) => [
    for (final c in _cylinders)
      if (c.placed
          ? c.drawdown.breathedSecondsBetween(from, to) > 0
          : c.drawdown.dropBetween(from, to) > 0)
        c.tank.id,
  ];

  /// The gas left at [t], in bar of the reference cylinder: what a
  /// consumption curve reads drops from. Cylinders that cannot be related
  /// to the reference add nothing, as the dive's own SAC leaves them out.
  double referenceBarAt(int t) {
    var bar = 0.0;
    for (final c in _cylinders) {
      final ratio = c.referenceRatio;
      if (ratio != null) bar += ratio * c.drawdown.pressureAt(t);
    }
    return bar;
  }

  /// The gas taken from [from] to [to] by every cylinder, or by [tankId]
  /// alone, over the underwater time of the stretch (or, for one cylinder,
  /// the time it was breathed in it). Null when no underwater time falls in
  /// it.
  StretchGas? stretch(int from, int to, {String? tankId}) {
    if (to <= from) return null;
    final cylinders = tankId == null
        ? _cylinders
        : _cylinders.where((c) => c.tank.id == tankId && c.placed).toList();
    final windows = tankId == null
        ? _within(intervals, from, to)
        : cylinders.isEmpty
        ? const <TankUsageWindow>[]
        : cylinders.single.drawdown.windows.within(from, to);
    final seconds = windows.breathedSeconds;
    if (seconds <= 0) return null;
    final depth =
        timeWeightedMeanAcross(
          profile,
          windows: windows,
          time: (p) => p.timestamp,
          value: (p) => p.depth,
        ) ??
        0;

    var referenceBar = 0.0;
    double? liters = 0;
    for (final c in cylinders) {
      final drop = c.drawdown.dropBetween(from, to);
      if (drop <= 0) continue;
      final ratio = tankId == null ? c.referenceRatio : 1.0;
      if (ratio != null) referenceBar += drop * ratio;
      final perBar = c.litersPerBar;
      if (perBar == null) {
        liters = null;
      } else if (liters != null) {
        liters += drop * perBar;
      }
    }
    return (
      referenceBar: referenceBar,
      liters: liters,
      breathingSeconds: seconds,
      avgDepth: depth,
      ambientBar: environment.pressureAtDepth(depth),
    );
  }

  static List<TankUsageWindow> _within(
    List<GasUseInterval> intervals,
    int from,
    int to,
  ) => <TankUsageWindow>[
    for (final i in intervals) (start: i.start, end: i.end),
  ].within(from, to);
}
