import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/insights/domain/conditions/conditions_row.dart';

/// What the Insights map's Current and Wind layers read (issue #6412), and
/// the rules that turn it into arrows. Directions are counted, never
/// averaged: a site with an ebb and a flood has two arrows, where a mean
/// would point across both.

/// The eight compass points, clockwise from north.
const List<CurrentDirection> kCompassPoints = [
  CurrentDirection.north,
  CurrentDirection.northEast,
  CurrentDirection.east,
  CurrentDirection.southEast,
  CurrentDirection.south,
  CurrentDirection.southWest,
  CurrentDirection.west,
  CurrentDirection.northWest,
];

/// Degrees clockwise from north of a compass [point].
double compassBearing(CurrentDirection point) =>
    kCompassPoints.indexOf(point) * 45.0;

/// The way a wind from [bearing] blows. A dive stores where its wind comes
/// from, as a forecast names it.
double downwindBearing(double bearing) => (bearing + 180) % 360;

/// What one dive says about its current or its wind.
enum MapReadingKind {
  /// One of the eight compass points.
  heading,

  /// No current, or calm.
  none,
  variable,

  /// A strength or a speed with no direction.
  magnitudeOnly,
  notRecorded,
}

typedef MapReading = ({MapReadingKind kind, CurrentDirection? point});

MapReading? _byDirection(String? direction) =>
    switch (parseStoredEnum(CurrentDirection.values, direction)) {
      null => null,
      CurrentDirection.none => (kind: MapReadingKind.none, point: null),
      CurrentDirection.variable => (kind: MapReadingKind.variable, point: null),
      final point => (kind: MapReadingKind.heading, point: point),
    };

/// A dive's current, from its stored [direction] and [strength]. Text this
/// build does not know, written by a newer one, is no reading.
MapReading classifyCurrent(String? direction, String? strength) =>
    _byDirection(direction) ??
    (
      kind: switch (parseStoredEnum(CurrentStrength.values, strength)) {
        null => MapReadingKind.notRecorded,
        CurrentStrength.none => MapReadingKind.none,
        _ => MapReadingKind.magnitudeOnly,
      },
      point: null,
    );

/// A dive's wind, from its stored [direction] and whether it has a speed.
/// A speed of 0 ([still]) is calm whatever the direction: the weather
/// lookup stores a direction for still air too, and never "None".
MapReading classifyWind(
  String? direction, {
  required bool hasSpeed,
  bool still = false,
}) => still
    ? (kind: MapReadingKind.none, point: null)
    : _byDirection(direction) ??
          (
            kind: hasSpeed
                ? MapReadingKind.magnitudeOnly
                : MapReadingKind.notRecorded,
            point: null,
          );

/// The dives with one heading.
class MapHeadingTally extends Equatable {
  const MapHeadingTally({
    required this.dives,
    this.strengths = const {},
    this.speedSum = 0,
    this.speedDives = 0,
  });

  final int dives;

  /// Dives by recorded strength: light, moderate and strong only.
  final Map<CurrentStrength, int> strengths;

  /// How many dives had one of those strengths.
  int get strengthDives => strengths.values.fold(0, (n, dives) => n + dives);

  /// The wind speeds (m/s) added up, and how many dives had one.
  final double speedSum;
  final int speedDives;

  MapHeadingTally operator +(MapHeadingTally other) => MapHeadingTally(
    dives: dives + other.dives,
    strengths: {
      for (final s in {...strengths.keys, ...other.strengths.keys})
        s: (strengths[s] ?? 0) + (other.strengths[s] ?? 0),
    },
    speedSum: speedSum + other.speedSum,
    speedDives: speedDives + other.speedDives,
  );

  @override
  List<Object?> get props => [dives, strengths, speedSum, speedDives];
}

/// The readings of one site's dives, or of several sites' added together.
class MapArrowTally extends Equatable {
  const MapArrowTally({
    this.headings = const {},
    this.none = 0,
    this.variable = 0,
    this.magnitudeOnly = 0,
    this.notRecorded = 0,
  });

  final Map<CurrentDirection, MapHeadingTally> headings;
  final int none;
  final int variable;
  final int magnitudeOnly;
  final int notRecorded;

  int get headingDives => headings.values.fold(0, (n, h) => n + h.dives);

  /// Dives with any reading.
  int get recorded => headingDives + none + variable + magnitudeOnly;
  int get dives => recorded + notRecorded;

  /// Something was recorded, but nothing an arrow could point along.
  bool get hasRoundMark => headings.isEmpty && recorded > 0;
  bool get drawsMark => recorded > 0;

  static MapArrowTally combine(Iterable<MapArrowTally> tallies) {
    final headings = <CurrentDirection, MapHeadingTally>{};
    var none = 0;
    var variable = 0;
    var magnitudeOnly = 0;
    var notRecorded = 0;
    for (final tally in tallies) {
      for (final MapEntry(:key, :value) in tally.headings.entries) {
        final held = headings[key];
        headings[key] = held == null ? value : held + value;
      }
      none += tally.none;
      variable += tally.variable;
      magnitudeOnly += tally.magnitudeOnly;
      notRecorded += tally.notRecorded;
    }
    return MapArrowTally(
      headings: headings,
      none: none,
      variable: variable,
      magnitudeOnly: magnitudeOnly,
      notRecorded: notRecorded,
    );
  }

  @override
  List<Object?> get props => [
    headings,
    none,
    variable,
    magnitudeOnly,
    notRecorded,
  ];
}

/// Builds a [MapArrowTally] from grouped rows.
class MapArrowTallyBuilder {
  final Map<CurrentDirection, MapHeadingTally> _headings = {};
  final Map<MapReadingKind, int> _others = {};

  /// [dives] dives with this stored [direction] and [strength].
  void addCurrent(String? direction, String? strength, int dives) {
    final reading = classifyCurrent(direction, strength);
    final known = parseStoredEnum(CurrentStrength.values, strength);
    _add(
      reading,
      MapHeadingTally(
        dives: dives,
        strengths: known == null || known == CurrentStrength.none
            ? const {}
            : {known: dives},
      ),
    );
  }

  /// [dives] dives with this stored [direction], [speedDives] of them with
  /// a speed, adding up to [speedSum] m/s, and [stillDives] of those with a
  /// speed of 0.
  void addWind(
    String? direction, {
    required int dives,
    required double speedSum,
    required int speedDives,
    int stillDives = 0,
  }) {
    for (final (hasSpeed, still, count) in [
      (true, false, speedDives - stillDives),
      (true, true, stillDives),
      (false, false, dives - speedDives),
    ]) {
      if (count == 0) continue;
      final moving = hasSpeed && !still;
      _add(
        classifyWind(direction, hasSpeed: hasSpeed, still: still),
        MapHeadingTally(
          dives: count,
          speedSum: moving ? speedSum : 0,
          speedDives: moving ? count : 0,
        ),
      );
    }
  }

  void _add(MapReading reading, MapHeadingTally tally) {
    if (reading.point case final point?) {
      final held = _headings[point];
      _headings[point] = held == null ? tally : held + tally;
    } else {
      _others[reading.kind] = (_others[reading.kind] ?? 0) + tally.dives;
    }
  }

  MapArrowTally build() => MapArrowTally(
    headings: Map.unmodifiable(_headings),
    none: _others[MapReadingKind.none] ?? 0,
    variable: _others[MapReadingKind.variable] ?? 0,
    magnitudeOnly: _others[MapReadingKind.magnitudeOnly] ?? 0,
    notRecorded: _others[MapReadingKind.notRecorded] ?? 0,
  );
}

/// The headings of [tally], most dives first, ties clockwise from north.
List<CurrentDirection> rankedHeadings(MapArrowTally tally) =>
    [
      for (final point in kCompassPoints)
        if (tally.headings.containsKey(point)) point,
    ]..sort((a, b) {
      final byDives = tally.headings[b]!.dives.compareTo(
        tally.headings[a]!.dives,
      );
      // List.sort is not stable, so the tie is broken here.
      return byDives != 0
          ? byDives
          : compassBearing(a).compareTo(compassBearing(b));
    });

/// The headings drawn: the most common, and the next when it holds at
/// least a quarter of the dives that have a heading.
List<CurrentDirection> arrowHeadings(MapArrowTally tally) {
  final ranked = rankedHeadings(tally);
  if (ranked.length < 2) return ranked;
  final second = tally.headings[ranked[1]]!.dives;
  return ranked.sublist(0, 4 * second >= tally.headingDives ? 2 : 1);
}

/// The strength most of [heading]'s dives recorded, the stronger of a tie;
/// null when none recorded one.
CurrentStrength? typicalStrength(MapHeadingTally heading) {
  CurrentStrength? typical;
  for (final strength in CurrentStrength.values) {
    final dives = heading.strengths[strength] ?? 0;
    if (dives > 0 && dives >= (heading.strengths[typical] ?? 0)) {
      typical = strength;
    }
  }
  return typical;
}

/// An arrow's thickness step for [strength], 0 to 2.
int strengthStep(CurrentStrength? strength) => switch (strength) {
  null || CurrentStrength.none || CurrentStrength.light => 0,
  CurrentStrength.moderate => 1,
  CurrentStrength.strong => 2,
};

/// The mean wind speed of [heading]'s dives in m/s; null with none
/// recorded.
double? meanSpeed(MapHeadingTally heading) =>
    heading.speedDives == 0 ? null : heading.speedSum / heading.speedDives;

/// Where a wind arrow thickens, in m/s: from the start of a moderate breeze
/// (Beaufort 4) and of a strong breeze (Beaufort 6). A speed of exactly a
/// bound is past it, and the legend says so.
const List<double> kWindStepBounds = [5.5, 10.8];

/// An arrow's thickness step for a [mean] speed in m/s, 0 to 2.
int windStep(double? mean) =>
    mean == null ? 0 : kWindStepBounds.where((bound) => mean >= bound).length;

/// Current or wind by site, and the readings the map cannot place.
@immutable
class MapArrows {
  const MapArrows({
    required this.diverId,
    required this.bySite,
    this.offMap = const MapArrowTally(),
  });

  /// The diver these were read for (null: no active diver). Whoever shows
  /// this checks it against the diver now active.
  final String? diverId;
  final Map<String, MapArrowTally> bySite;

  /// The readings of the dives in the view with no site on the map.
  final MapArrowTally offMap;

  /// Dives in the view with nothing recorded, on the map or off it.
  int get notRecorded =>
      bySite.values.fold(offMap.notRecorded, (n, t) => n + t.notRecorded);

  /// Whether the layer draws a mark anywhere.
  bool get drawsAny => bySite.values.any((t) => t.drawsMark);
}
