import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';

/// How a dive's cylinders were carried (issue #3421). Every dive has exactly
/// one; `classifyTankConfiguration` sets the order the rules are checked.
enum TankBaseConfiguration {
  rebreather,

  /// A rebreather dive whose rebreather item is worn in sidemount (issue
  /// #5785). Its own base, so every dive still has exactly one.
  sidemountRebreather,

  /// Breathed from a hose fed from the surface (issue #5753), with any
  /// bailout or pony beside it.
  surfaceSupply,
  sidemount,
  twinBackmount,
  singleBackmount,
  other,
  noTanks,
}

/// What a dive carried beyond its base configuration. A dive can have any
/// number of these, so their counts are not shares of a whole.
enum TankConfigurationExtra { stages, decoGas, multiGas }

/// The base configuration and extras of one dive.
typedef TankConfigurationResult = ({
  TankBaseConfiguration base,
  Set<TankConfigurationExtra> extras,
});

/// How many dives share one classification.
typedef TankConfigurationGroup = ({TankConfigurationResult result, int dives});

/// What the classifier reads from one dive: the cylinders that count (a
/// consolidated dive's primary computer's plus any added by hand), its gas
/// switches in seconds from the dive's start, and whether it has a recorded
/// profile, which decides how much a missing switch says.
class TankConfigurationDive {
  const TankConfigurationDive({
    required this.diveMode,
    required this.tanks,
    this.gasSwitches = const [],
    required this.hasProfile,
    this.hasSidemountRebreather = false,
  });

  final DiveMode diveMode;
  final List<DiveTank> tanks;
  final List<({String tankId, int timestamp})> gasSwitches;
  final bool hasProfile;

  /// Whether the dive carries a rebreather item worn in sidemount, by
  /// `isSidemountRebreather` (issue #5785). Read only when the dive is a
  /// rebreather dive.
  final bool hasSidemountRebreather;
}

/// Dive counts per base configuration and per extra, over [totalDives]
/// dives. Both maps hold only non-zero counts.
class TankConfigurationStats extends Equatable {
  const TankConfigurationStats({
    required this.totalDives,
    required this.baseCounts,
    required this.extraCounts,
  });

  factory TankConfigurationStats.fromGroups(
    Iterable<TankConfigurationGroup> groups,
  ) {
    var total = 0;
    final base = <TankBaseConfiguration, int>{};
    final extras = <TankConfigurationExtra, int>{};
    for (final (:result, :dives) in groups) {
      total += dives;
      base.update(result.base, (n) => n + dives, ifAbsent: () => dives);
      for (final extra in result.extras) {
        extras.update(extra, (n) => n + dives, ifAbsent: () => dives);
      }
    }
    return TankConfigurationStats(
      totalDives: total,
      baseCounts: Map.unmodifiable(base),
      extraCounts: Map.unmodifiable(extras),
    );
  }

  static const empty = TankConfigurationStats(
    totalDives: 0,
    baseCounts: {},
    extraCounts: {},
  );

  final int totalDives;
  final Map<TankBaseConfiguration, int> baseCounts;
  final Map<TankConfigurationExtra, int> extraCounts;

  @override
  List<Object?> get props => [totalDives, baseCounts, extraCounts];
}
