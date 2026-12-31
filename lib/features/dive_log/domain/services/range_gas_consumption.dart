import 'dart:math' as math;

import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/utils/gas_compressibility.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/gas_use_window.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';
import 'package:submersion/features/dive_log/domain/services/range_profile_stats.dart';
import 'package:submersion/features/dive_log/domain/services/tank_pressure_lookup.dart';
import 'package:submersion/features/dive_log/domain/services/tank_usage_range.dart';

/// Gas consumption over part of a dive: [sac] in bar/min at the surface, in
/// bar of the dive's reference cylinder, and [rmv] in L/min at the surface.
/// Either is null when the data cannot give it.
typedef RangeGasConsumption = ({double? sac, double? rmv});

/// SAC and RMV between [startTimestamp] and [endTimestamp] (seconds from the
/// dive's start), for the profile range panel (#2928).
///
/// The same two lanes as `Dive.sac` and `Dive.rmvFor`, with each cylinder's
/// start and end pressure read from its transmitter series at the range
/// edges instead of the whole dive's, over the same underwater time: surface
/// time at the ends of the dive and in the middle counts for nothing (issue
/// #5308). A cylinder without a series adds
/// nothing: its logged start and end pressures say how much it dropped over
/// the dive, not when. The time is what the series of the cylinders a figure
/// counts cover of the range, since nothing says what was breathed outside
/// them. The depth is [profile]'s average over that same time (#3973), so
/// reaching a selection into time without pressure readings leaves the rate
/// alone. The range stops where [profile] does, which gas use with no depth
/// to set it against would otherwise be measured past. SAC follows
/// `referencePressureDrop`, with a cylinder whose readings reach the range and
/// did not fall measured at zero (#3974); RMV sums every cylinder with a
/// volume under [model]. Neither exists on a rebreather ([isRebreather]), whose
/// cylinders do not drain with the diver's breathing (issue #3673). A suit
/// inflation bottle adds nothing to either (issue #4243).
RangeGasConsumption rangeGasConsumption({
  required List<DiveTank> tanks,
  required Map<String, List<TankPressurePoint>> tankPressures,
  required int startTimestamp,
  required int endTimestamp,
  required List<DiveProfilePoint> profile,
  required GasModel model,
  bool isRebreather = false,
  DiveEnvironment environment = DiveEnvironment.standard,
}) {
  const none = (sac: null, rmv: null);
  // A suit inflation bottle is not breathed (issue #4243).
  tanks = breathingTanks(tanks);
  final span = plottedSpan(profile);
  if (isRebreather || span == null || tanks.isEmpty) return none;
  // An Avelo Hydrotank's pressure falls when water is pushed out, so a range
  // has no rate the dive itself does not (issue #4657).
  if (breathesUnmeasuredTank(tanks)) return none;

  final from = math.max(startTimestamp, span.start);
  final to = math.min(endTimestamp, span.end);
  if (to <= from) return none;

  final series = resolveTankPressureSeries(tanks, tankPressures);
  final pressures = <String, ({double start, double end})>{};
  final idle = <String>{};
  for (final tank in tanks) {
    final points = series[tank.id];
    if (points == null || points.length < 2) continue;
    final start = pressureAtTime(points, from);
    final end = pressureAtTime(points, to);
    if (start == null || end == null) continue;
    if (start - end > 0) {
      pressures[tank.id] = (start: start, end: end);
    } else if (_readsWithin(points, from, to)) {
      idle.add(tank.id);
    }
  }
  if (pressures.isEmpty) return none;

  // The underwater stretches of the dive, as the dive's own SAC divides by
  // (issue #5308): surface time at the ends and in the middle is no
  // breathing time at depth.
  final underwater = gasUseWindowOf(
    profile,
    time: (p) => p.timestamp,
    depth: (p) => p.depth,
  )?.intervals;

  // [amount] per minute at the surface, over the time and depth of the
  // cylinders it came from.
  double? surfaceRate(double amount, Iterable<DiveTank> counted) {
    final covered = _coverage(
      [for (final tank in counted) series[tank.id]!],
      from,
      to,
    );
    final windows = underwater == null
        ? covered
        : [for (final u in underwater) ...covered.within(u.start, u.end)];
    final seconds = windows.breathedSeconds;
    final avgDepth = rangeAverageDepth(profile: profile, windows: windows);
    if (seconds <= 0 || avgDepth == null) return null;
    // Ambient pressure in bar, the 1 bar reference gasVolume returns volumes
    // against.
    final ambientBar = environment.pressureAtDepth(avgDepth);
    return amount / (seconds / 60) / ambientBar;
  }

  final reference = sacReferenceTankOf(tanks)!;
  final drop = referencePressureDrop(
    reference: reference,
    tanks: tanks,
    dropOf: (tank) {
      final p = pressures[tank.id];
      if (p != null) return p.start - p.end;
      return idle.contains(tank.id) ? 0 : null;
    },
  );
  final sac = drop == null
      ? null
      : surfaceRate(drop, [
          for (final tank in tanks)
            if (pressures.containsKey(tank.id) &&
                referenceBarsPerBar(tank, reference, tanks) != null)
              tank,
        ]);

  double gasLiters = 0;
  final measured = <DiveTank>[];
  for (final tank in tanks) {
    final p = pressures[tank.id];
    final volume = consumptionVolume(tank, tanks);
    if (p == null || volume == null) continue;
    double volumeAt(double bar) => gasVolume(
      tankSizeLiters: volume,
      pressureBar: bar,
      o2Percent: tank.gasMix.o2,
      hePercent: tank.gasMix.he,
      model: model,
    );
    final liters = volumeAt(p.start) - volumeAt(p.end);
    if (liters > 0) {
      gasLiters += liters;
      measured.add(tank);
    }
  }
  final rmv = gasLiters > 0 ? surfaceRate(gasLiters, measured) : null;

  return (sac: sac, rmv: rmv);
}

/// Whether [points] overlap the range. `pressureAtTime` holds the nearest
/// reading outside a series, which reads as flat without measuring anything.
bool _readsWithin(List<TankPressurePoint> points, int start, int end) {
  final times = points.map((p) => p.timestamp);
  return times.reduce(math.max) > start && times.reduce(math.min) < end;
}

/// The stretches of [start] to [end] that [series] read between them, in time
/// order and not overlapping. A pressure that fell has a series overlapping
/// the range, even when the range sits between two of its readings, so a
/// stretch has a length unless all of a series' readings share one timestamp.
List<TankUsageWindow> _coverage(
  Iterable<List<TankPressurePoint>> series,
  int start,
  int end,
) {
  final windows = [
    for (final points in series)
      (
        start: math.max(start, points.map((p) => p.timestamp).reduce(math.min)),
        end: math.min(end, points.map((p) => p.timestamp).reduce(math.max)),
      ),
  ]..sort((a, b) => a.start.compareTo(b.start));

  final merged = <TankUsageWindow>[];
  for (final window in windows) {
    final last = merged.lastOrNull;
    if (last != null && window.start <= last.end) {
      merged.last = (start: last.start, end: math.max(last.end, window.end));
    } else {
      merged.add(window);
    }
  }
  return merged;
}
