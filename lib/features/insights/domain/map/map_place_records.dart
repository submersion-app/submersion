import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';

/// What the Insights map's places layers read (issue #6306): dive centres
/// with their gas fills, wished sites, sites not dived and site landmarks.
/// Light values, never the records themselves.

/// What a gas fill was, as far as its ledger entry says.
enum MapFillMix { air, nitrox, oxygen, trimix, heliox, unknown }

/// The mix of a fill from the mix ordered ([o2], [he]), or from what the
/// analyser read when nothing was ordered. Percentages.
///
/// Helium above zero is trimix, or heliox when oxygen and helium leave no
/// room for nitrogen. Without helium the names are [GasMix]'s, which is
/// what the trip's gas ledger shows for the same fill: 99 or more oxygen is
/// oxygen, above 22 nitrox, 20 to 22 air. Anything else (no value, or one
/// no gas can have) is unknown rather than a guess.
MapFillMix fillMixOf({
  double? o2,
  double? he,
  double? analyzedO2,
  double? analyzedHe,
}) {
  final ordered = o2 != null || he != null;
  final oxygen = ordered ? o2 : analyzedO2;
  final helium = (ordered ? he : analyzedHe) ?? 0;
  bool percent(double? v) => v != null && v.isFinite && v >= 0 && v <= 100;
  if (!percent(helium) || (oxygen != null && !percent(oxygen))) {
    return MapFillMix.unknown;
  }
  if (helium > 0) {
    return oxygen != null && oxygen + helium >= 99.5
        ? MapFillMix.heliox
        : MapFillMix.trimix;
  }
  if (oxygen == null) return MapFillMix.unknown;
  final gas = GasMix(o2: oxygen);
  if (gas.isOxygen) return MapFillMix.oxygen;
  if (gas.isNitrox) return MapFillMix.nitrox;
  if (gas.isAir) return MapFillMix.air;
  return MapFillMix.unknown;
}

/// What a dive centre's mark is sized by.
enum MapCentreSizeBy { dives, fills, same }

/// A dive centre with what the diver did there, under the Insights filter.
@immutable
class MapDiveCentre {
  const MapDiveCentre({
    required this.id,
    required this.name,
    required this.position,
    required this.dives,
    this.firstDive,
    this.lastDive,
    required this.fills,
    this.fillsByMix = const {},
  });

  final String id;
  final String name;
  final LatLng position;

  /// The dives in scope that name this centre, and their span.
  final int dives;
  final DateTime? firstDive;
  final DateTime? lastDive;

  /// The trip ledger fills in scope that name this centre.
  final int fills;
  final Map<MapFillMix, int> fillsByMix;

  /// What the mark is sized by under [by]; nothing when all are the same.
  double sizeValue(MapCentreSizeBy by) => switch (by) {
    MapCentreSizeBy.dives => dives.toDouble(),
    MapCentreSizeBy.fills => fills.toDouble(),
    MapCentreSizeBy.same => 0,
  };

  /// The mixes filled here, most first, then in the enum's order.
  List<(MapFillMix mix, int count)> get mixesMostFirst {
    final entries = fillsByMix.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.index.compareTo(b.key.index);
      });
    return [for (final e in entries) (e.key, e.value)];
  }
}

/// The dive centres to draw, and what the layer counted but cannot place.
@immutable
class MapDiveCentres {
  const MapDiveCentres({
    required this.centres,
    required this.noPosition,
    required this.fillsNoCentre,
    required this.hasPassportFills,
  });

  static const empty = MapDiveCentres(
    centres: [],
    noPosition: 0,
    fillsNoCentre: 0,
    hasPassportFills: false,
  );

  final List<MapDiveCentre> centres;

  /// Centres that would be drawn but have no usable position.
  final int noPosition;

  /// Trip ledger fills in scope that name no dive centre.
  final int fillsNoCentre;

  /// Whether the diver has fills in a cylinder's own history, which carry
  /// only a free-text station name and so have no place.
  final bool hasPassportFills;
}

/// A site's name and position: what a distance is measured from.
@immutable
class MapSitePoint {
  const MapSitePoint({
    required this.siteId,
    required this.name,
    required this.position,
  });

  final String siteId;
  final String name;
  final LatLng position;
}

/// One trip that wishes for a site.
@immutable
class MapWishTrip {
  const MapWishTrip({
    required this.tripId,
    required this.name,
    this.start,
    this.end,
    this.planned = false,
  });

  final String tripId;
  final String name;
  final DateTime? start;
  final DateTime? end;

  /// Whether a dive is planned at the site on this trip.
  final bool planned;
}

/// A site with a wish that still stands on at least one trip.
@immutable
class MapWishSite {
  const MapWishSite({
    required this.siteId,
    required this.name,
    required this.position,
    required this.trips,
  });

  final String siteId;
  final String name;
  final LatLng position;

  /// Soonest first; trips with no dates last.
  final List<MapWishTrip> trips;
}

/// The wished sites the map can draw, and how many it cannot place.
@immutable
class MapWishes {
  const MapWishes(this.sites, this.noPosition);

  static const empty = MapWishes([], 0);

  final List<MapWishSite> sites;
  final int noPosition;
}

/// A site in the diver's library with no dive that counts.
@immutable
class MapUndivedSite {
  const MapUndivedSite({
    required this.siteId,
    required this.name,
    required this.position,
    this.place,
    this.wished = false,
  });

  final String siteId;
  final String name;
  final LatLng position;

  /// Its region, else its country.
  final String? place;

  /// Whether a wish for it still stands on some trip.
  final bool wished;
}

/// The sites not dived that the map can draw, and how many it cannot
/// place: the Sites page counts those as not dived too.
@immutable
class MapUndived {
  const MapUndived(this.sites, this.noPosition);

  static const empty = MapUndived([], 0);

  final List<MapUndivedSite> sites;
  final int noPosition;
}

/// A feature the diver marked on a site: a wreck, a mooring, a hazard.
@immutable
class MapLandmark {
  const MapLandmark({
    required this.id,
    required this.siteId,
    required this.siteName,
    required this.typeName,
    this.name = '',
    required this.position,
    this.sitePosition,
    this.bearingDeg,
    this.depthMeters,
    this.notes = '',
  });

  final String id;
  final String siteId;
  final String siteName;

  /// The stored type name, which may be one this build does not know.
  final String typeName;
  final String name;
  final LatLng position;

  /// Where its site is, when the map can draw that: the site's own mark
  /// sits there, and a landmark must not cover it.
  final LatLng? sitePosition;
  final double? bearingDeg;
  final double? depthMeters;
  final String notes;
}

/// The landmarks the map can draw, and how many it cannot place.
@immutable
class MapLandmarks {
  const MapLandmarks(this.landmarks, this.noPosition);

  static const empty = MapLandmarks([], 0);

  final List<MapLandmark> landmarks;
  final int noPosition;
}

/// The zoom from which landmarks are drawn. Below it the features of one
/// site sit on top of each other and of the site's bubble.
const double kLandmarkMinZoom = 14;

/// Where a landmark that shares its place sits: `slot` of `of` on a ring of
/// `radius` pixels around `anchor`, which is its site's position when the
/// group holds its site and the middle of the group when it does not.
typedef LandmarkSlot = ({int slot, int of, LatLng anchor, double radius});

/// The side of a map tile in pixels at zoom 0 (Web Mercator).
const double _tilePixels = 256;

/// The latitude Web Mercator stops at.
const double _mercatorMaxLatitude = 85.05112878;

/// A group of landmarks whose marks are set around one point, and the
/// sites whose own marks that point must stay clear for.
class _LandmarkGroup {
  _LandmarkGroup(this.members, this.sites, this.x, this.y);

  /// The landmarks in it, as indexes. None for a site standing alone.
  final List<int> members;

  /// The sites in it, as indexes: a site is in the group of any landmark
  /// whose mark would reach the site's own.
  final List<int> sites;

  /// The middle of its sites when it has any, since a site does not move,
  /// and of its members when it has none, in pixels at the closest zoom.
  final double x;
  final double y;

  /// The ring its marks are set on: wide enough that neighbours touch and,
  /// around a site, that none reaches the site's own mark. Nothing for a
  /// lone mark with no site, which stays where it is.
  double ring(double footprint, double siteReach) {
    final apart = members.length < 2
        ? 0.0
        : landmarkRingRadius(members.length, footprint);
    return sites.isEmpty ? apart : math.max(apart, siteReach + footprint / 2);
  }

  /// How far from its middle the group reaches: a site's own mark, or the
  /// ring its marks are set on and a half width more.
  double reach(double footprint, double siteReach) =>
      members.isEmpty ? siteReach : ring(footprint, siteReach) + footprint / 2;
}

/// The radius of the ring [count] marks of [footprint] pixels are set on
/// so that neighbours touch and none covers another. Two sit half a mark
/// either side of the middle.
double landmarkRingRadius(int count, double footprint) =>
    (footprint / 2) / math.sin(math.pi / count);

/// For each landmark whose mark would overlap another's, or its own site's,
/// at [closestZoom], the closest the map zooms, its place in a group set
/// around one point. A landmark whose mark stands clear is not in the map.
///
/// Marks that overlap cover each other, and the one on top takes every
/// tap. Zooming in parts most of them; those it cannot part (an entry and
/// a mooring marked on one spot, two features a few metres apart) are set
/// on a ring around their middle, each with room of its own. Overlap is
/// judged in pixels, as the marks are drawn: [footprint] is a mark's width,
/// and a metre is a different number of pixels at every latitude and zoom.
///
/// A site's own mark sits on the site's position and reaches [siteReach]
/// pixels from it. A landmark marked on that spot would cover it at every
/// zoom landmarks are drawn at, so a group that reaches a site is set
/// around the site, on a ring that leaves the site's mark clear: the site
/// keeps its centre, as it does among the other layers' marks.
///
/// Groups are merged until none reaches into another, so a mark is never
/// moved onto a neighbour: a chain of near marks is one group, and so is a
/// mark that a pair's ring would cover. Looked up through a grid, so a
/// library of thousands costs little.
Map<String, LandmarkSlot> landmarkSlots(
  List<MapLandmark> landmarks, {
  required double closestZoom,
  required double footprint,
  required double siteReach,
}) {
  // One point per site that has a landmark: only its own landmarks are
  // marked on or beside it.
  final sitePoints = <String, LatLng>{
    for (final l in landmarks) l.siteId: ?l.sitePosition,
  }.values.toList();
  if (landmarks.isEmpty) return const {};
  if (landmarks.length < 2 && sitePoints.isEmpty) return const {};
  final world = _tilePixels * math.pow(2, closestZoom);
  double xOf(double longitude) => (longitude + 180) / 360 * world;
  double yOf(double latitude) {
    final sine = math.sin(
      latitude.clamp(-_mercatorMaxLatitude, _mercatorMaxLatitude) *
          math.pi /
          180,
    );
    return (0.5 - math.log((1 + sine) / (1 - sine)) / (4 * math.pi)) * world;
  }

  // The short way round, so the date line parts no two neighbours.
  double across(double from, double to) =>
      ((to - from + world * 1.5) % world) - world / 2;

  final xs = [for (final l in landmarks) xOf(l.position.longitude)];
  final ys = [for (final l in landmarks) yOf(l.position.latitude)];
  final siteXs = [for (final p in sitePoints) xOf(p.longitude)];
  final siteYs = [for (final p in sitePoints) yOf(p.latitude)];

  _LandmarkGroup groupOf(List<int> members, List<int> sites) {
    // Around its sites when it has any: a site's mark does not move.
    final (around, px, py) = sites.isEmpty
        ? (members, xs, ys)
        : (sites, siteXs, siteYs);
    final x0 = px[around.first];
    var dx = 0.0, y = 0.0;
    for (final i in around) {
      dx += across(x0, px[i]);
      y += py[i];
    }
    return _LandmarkGroup(
      members,
      sites,
      (x0 + dx / around.length) % world,
      y / around.length,
    );
  }

  var groups = [
    for (var i = 0; i < landmarks.length; i++) groupOf([i], const []),
    for (var i = 0; i < sitePoints.length; i++) groupOf(const [], [i]),
  ];
  while (true) {
    final reaches = [for (final g in groups) g.reach(footprint, siteReach)];
    final cell = 2 * reaches.reduce(math.max);
    final columns = math.max(1, (world / cell).floor());
    (int, int) cellOf(_LandmarkGroup g) =>
        ((g.x / cell).floor() % columns, (g.y / cell).floor());
    final grid = <(int, int), List<int>>{};
    for (var i = 0; i < groups.length; i++) {
      (grid[cellOf(groups[i])] ??= []).add(i);
    }

    // Which group each group has joined.
    final joined = [for (var i = 0; i < groups.length; i++) i];
    int rootOf(int i) {
      var root = i;
      while (joined[root] != root) {
        root = joined[root];
      }
      return root;
    }

    var merged = false;
    for (var i = 0; i < groups.length; i++) {
      final (column, row) = cellOf(groups[i]);
      for (var dc = -1; dc <= 1; dc++) {
        for (var dr = -1; dr <= 1; dr++) {
          final near = grid[((column + dc) % columns, row + dr)];
          if (near == null) continue;
          for (final j in near) {
            if (j <= i) continue;
            final dx = across(groups[i].x, groups[j].x);
            final dy = groups[j].y - groups[i].y;
            final clear = reaches[i] + reaches[j];
            if (dx * dx + dy * dy < clear * clear) {
              final a = rootOf(i), b = rootOf(j);
              if (a != b) {
                joined[b] = a;
                merged = true;
              }
            }
          }
        }
      }
    }
    if (!merged) break;
    final members = <int, List<int>>{};
    final sites = <int, List<int>>{};
    for (var i = 0; i < groups.length; i++) {
      (members[rootOf(i)] ??= []).addAll(groups[i].members);
      (sites[rootOf(i)] ??= []).addAll(groups[i].sites);
    }
    groups = [
      for (final root in members.keys) groupOf(members[root]!, sites[root]!),
    ];
  }

  final slots = <String, LandmarkSlot>{};
  for (final group in groups) {
    // A mark that stands clear of every other, and of its site, stays put.
    if (group.members.isEmpty) continue;
    if (group.members.length < 2 && group.sites.isEmpty) continue;
    final radius = group.ring(footprint, siteReach);
    final mercator = math.pi * (1 - 2 * group.y / world);
    final anchor = LatLng(
      math.atan((math.exp(mercator) - math.exp(-mercator)) / 2) * 180 / math.pi,
      group.x / world * 360 - 180,
    );
    final ids = [for (final m in group.members) landmarks[m].id]..sort();
    for (final (slot, id) in ids.indexed) {
      slots[id] = (slot: slot, of: ids.length, anchor: anchor, radius: radius);
    }
  }
  return slots;
}
