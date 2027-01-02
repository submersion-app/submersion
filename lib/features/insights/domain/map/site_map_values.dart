import 'package:equatable/equatable.dart';

import 'package:submersion/features/insights/domain/map/map_compare.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';

/// A running total and how many values went into it.
///
/// Sites carry sums and counts rather than means so that a merged bubble can
/// combine sites correctly: a site with 200 dives must weigh more than one
/// with 2, which averaging their averages would lose.
class SumCount extends Equatable {
  const SumCount(this.sum, this.count);

  static const zero = SumCount(0, 0);

  final double sum;
  final int count;

  /// The mean, or null when no value was counted.
  double? get mean => count == 0 ? null : sum / count;

  SumCount operator +(SumCount other) =>
      SumCount(sum + other.sum, count + other.count);

  @override
  List<Object?> get props => [sum, count];
}

/// What the Insights map knows about the dives at one site, or at several
/// sites merged into one bubble.
class SiteMapValues extends Equatable {
  const SiteMapValues({
    required this.diveCount,
    required this.runtimeSeconds,
    this.deepestMeters,
    this.averageDepth = SumCount.zero,
    this.waterTemperature = SumCount.zero,
    this.rating = SumCount.zero,
    this.firstDive,
    this.lastDive,
    this.speciesIds = const {},
    this.money = SumCount.zero,
    this.gearDives,
    this.recentDives,
    this.priorDives,
    this.compare,
  });

  final int diveCount;

  /// Total measured runtime; dives without one add nothing.
  final int runtimeSeconds;

  /// The deepest max depth, or null when no dive recorded one.
  final double? deepestMeters;

  final SumCount averageDepth;
  final SumCount waterTemperature;
  final SumCount rating;

  /// The earliest and latest dive at the site.
  final DateTime? firstDive;
  final DateTime? lastDive;

  /// The species sighted, kept as ids so a merged bubble takes the union.
  final Set<String> speciesIds;

  /// Money in the chosen currency: the amount, and how many dives carry it.
  final SumCount money;

  /// Dives that used the picked gear item; null when none is picked.
  final int? gearDives;

  /// Dives in the last 12 months and in the 12 before; null until read.
  final int? recentDives;
  final int? priorDives;

  /// The dives of each of the two groups compared; null while the map
  /// compares none. [diveCount] stays the first group's.
  final SiteCompareCounts? compare;

  /// The value [m] colors by, or null when no dive recorded it.
  double? measure(SiteMapMeasure m) => switch (m) {
    SiteMapMeasure.deepest => deepestMeters,
    SiteMapMeasure.averageDepth => averageDepth.mean,
    SiteMapMeasure.waterTemperature => waterTemperature.mean,
    SiteMapMeasure.rating => rating.mean,
    SiteMapMeasure.species =>
      speciesIds.isEmpty ? null : speciesIds.length.toDouble(),
    SiteMapMeasure.spentPerDive => money.mean,
    SiteMapMeasure.firstVisit => firstDive?.millisecondsSinceEpoch.toDouble(),
    SiteMapMeasure.lastVisit => lastDive?.millisecondsSinceEpoch.toDouble(),
    SiteMapMeasure.yearChange => _yearChange,
    SiteMapMeasure.gearShare => _gearShare,
  };

  double? get _yearChange {
    final recent = recentDives ?? 0;
    final prior = priorDives ?? 0;
    if (recent == 0 && prior == 0) return null;
    return (recent - prior).toDouble();
  }

  double? get _gearShare {
    final used = gearDives;
    if (used == null || diveCount == 0) return null;
    return 100 * used / diveCount;
  }

  /// The value a bubble's area stands for under [s].
  double size(SiteMapSizeBy s) => switch (s) {
    SiteMapSizeBy.dives => diveCount.toDouble(),
    SiteMapSizeBy.time => runtimeSeconds.toDouble(),
    SiteMapSizeBy.species => speciesIds.length.toDouble(),
    SiteMapSizeBy.money => money.sum,
    SiteMapSizeBy.same => 1,
  };

  /// One value for several sites: counts, time and money add, the deepest
  /// and the last visit are the latest, the first visit the earliest,
  /// species the union, and means are weighted by the dives that recorded
  /// a value. A count read for some parts only treats the rest as 0.
  static SiteMapValues combine(Iterable<SiteMapValues> parts) {
    var dives = 0;
    var seconds = 0;
    double? deepest;
    var avgDepth = SumCount.zero;
    var temp = SumCount.zero;
    var rating = SumCount.zero;
    DateTime? first;
    DateTime? last;
    final species = <String>{};
    var money = SumCount.zero;
    int? gear;
    int? recent;
    int? prior;
    SiteCompareCounts? compare;
    int? add(int? total, int? part) =>
        part == null ? total : (total ?? 0) + part;
    for (final p in parts) {
      dives += p.diveCount;
      seconds += p.runtimeSeconds;
      final d = p.deepestMeters;
      if (d != null && (deepest == null || d > deepest)) deepest = d;
      avgDepth += p.averageDepth;
      temp += p.waterTemperature;
      rating += p.rating;
      final f = p.firstDive;
      if (f != null && (first == null || f.isBefore(first))) first = f;
      final l = p.lastDive;
      if (l != null && (last == null || l.isAfter(last))) last = l;
      species.addAll(p.speciesIds);
      money += p.money;
      gear = add(gear, p.gearDives);
      recent = add(recent, p.recentDives);
      prior = add(prior, p.priorDives);
      final c = p.compare;
      if (c != null) compare = compare == null ? c : compare + c;
    }
    return SiteMapValues(
      diveCount: dives,
      runtimeSeconds: seconds,
      deepestMeters: deepest,
      averageDepth: avgDepth,
      waterTemperature: temp,
      rating: rating,
      firstDive: first,
      lastDive: last,
      speciesIds: Set.unmodifiable(species),
      money: money,
      gearDives: gear,
      recentDives: recent,
      priorDives: prior,
      compare: compare,
    );
  }

  SiteMapValues copyWith({
    int? diveCount,
    int? runtimeSeconds,
    double? deepestMeters,
    SumCount? averageDepth,
    SumCount? waterTemperature,
    SumCount? rating,
    DateTime? firstDive,
    DateTime? lastDive,
    Set<String>? speciesIds,
    SumCount? money,
    int? gearDives,
    int? recentDives,
    int? priorDives,
    SiteCompareCounts? compare,
  }) {
    return SiteMapValues(
      diveCount: diveCount ?? this.diveCount,
      runtimeSeconds: runtimeSeconds ?? this.runtimeSeconds,
      deepestMeters: deepestMeters ?? this.deepestMeters,
      averageDepth: averageDepth ?? this.averageDepth,
      waterTemperature: waterTemperature ?? this.waterTemperature,
      rating: rating ?? this.rating,
      firstDive: firstDive ?? this.firstDive,
      lastDive: lastDive ?? this.lastDive,
      speciesIds: speciesIds ?? this.speciesIds,
      money: money ?? this.money,
      gearDives: gearDives ?? this.gearDives,
      recentDives: recentDives ?? this.recentDives,
      priorDives: priorDives ?? this.priorDives,
      compare: compare ?? this.compare,
    );
  }

  @override
  List<Object?> get props => [
    diveCount,
    runtimeSeconds,
    deepestMeters,
    averageDepth,
    waterTemperature,
    rating,
    firstDive,
    lastDive,
    speciesIds,
    money,
    gearDives,
    recentDives,
    priorDives,
    compare,
  ];
}

/// One site on the Insights map, with the dives in scope there.
class SiteMapAggregate extends Equatable {
  const SiteMapAggregate({
    required this.siteId,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.values,
  });

  final String siteId;
  final String name;
  final double latitude;
  final double longitude;
  final SiteMapValues values;

  @override
  List<Object?> get props => [siteId, name, latitude, longitude, values];
}

/// Two sites dived one after the other, in either order, and how often.
///
/// [siteAId] is always the smaller id, so a pair travelled both ways is one
/// pair.
class SiteJourneyPair extends Equatable {
  const SiteJourneyPair({
    required this.siteAId,
    required this.siteBId,
    required this.latitudeA,
    required this.longitudeA,
    required this.latitudeB,
    required this.longitudeB,
    required this.trips,
    required this.lastTravelled,
  });

  final String siteAId;
  final String siteBId;
  final double latitudeA;
  final double longitudeA;
  final double latitudeB;
  final double longitudeB;
  final int trips;

  /// The latest dive that completed a hop between the two; for ordering.
  final DateTime lastTravelled;

  @override
  List<Object?> get props => [
    siteAId,
    siteBId,
    latitudeA,
    longitudeA,
    latitudeB,
    longitudeB,
    trips,
    lastTravelled,
  ];
}
