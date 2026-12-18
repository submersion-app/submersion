import 'package:equatable/equatable.dart';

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
  });

  final int diveCount;

  /// Total measured runtime; dives without one add nothing.
  final int runtimeSeconds;

  /// The deepest max depth, or null when no dive recorded one.
  final double? deepestMeters;

  final SumCount averageDepth;
  final SumCount waterTemperature;
  final SumCount rating;

  /// The value [m] colors by, or null when no dive recorded it.
  double? measure(SiteMapMeasure m) => switch (m) {
    SiteMapMeasure.deepest => deepestMeters,
    SiteMapMeasure.averageDepth => averageDepth.mean,
    SiteMapMeasure.waterTemperature => waterTemperature.mean,
    SiteMapMeasure.rating => rating.mean,
  };

  /// The value a bubble's area stands for under [s].
  double size(SiteMapSizeBy s) => switch (s) {
    SiteMapSizeBy.dives => diveCount.toDouble(),
    SiteMapSizeBy.time => runtimeSeconds.toDouble(),
    SiteMapSizeBy.same => 1,
  };

  /// One value for several sites: counts and time add, the deepest is the
  /// maximum, and means are weighted by the dives that recorded a value.
  static SiteMapValues combine(Iterable<SiteMapValues> parts) {
    var dives = 0;
    var seconds = 0;
    double? deepest;
    var avgDepth = SumCount.zero;
    var temp = SumCount.zero;
    var rating = SumCount.zero;
    for (final p in parts) {
      dives += p.diveCount;
      seconds += p.runtimeSeconds;
      final d = p.deepestMeters;
      if (d != null && (deepest == null || d > deepest)) deepest = d;
      avgDepth += p.averageDepth;
      temp += p.waterTemperature;
      rating += p.rating;
    }
    return SiteMapValues(
      diveCount: dives,
      runtimeSeconds: seconds,
      deepestMeters: deepest,
      averageDepth: avgDepth,
      waterTemperature: temp,
      rating: rating,
    );
  }

  SiteMapValues copyWith({
    int? diveCount,
    int? runtimeSeconds,
    double? deepestMeters,
    SumCount? averageDepth,
    SumCount? waterTemperature,
    SumCount? rating,
  }) {
    return SiteMapValues(
      diveCount: diveCount ?? this.diveCount,
      runtimeSeconds: runtimeSeconds ?? this.runtimeSeconds,
      deepestMeters: deepestMeters ?? this.deepestMeters,
      averageDepth: averageDepth ?? this.averageDepth,
      waterTemperature: waterTemperature ?? this.waterTemperature,
      rating: rating ?? this.rating,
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
