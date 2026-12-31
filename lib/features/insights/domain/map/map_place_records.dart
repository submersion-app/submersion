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
  final double? bearingDeg;
  final double? depthMeters;
  final String notes;
}

/// The zoom from which landmarks are drawn. Below it the features of one
/// site sit on top of each other and of the site's bubble.
const double kLandmarkMinZoom = 14;

/// How close two landmarks are before the map cannot tell their marks
/// apart at its closest zoom, in metres. An entry and a mooring marked on
/// the same spot are one position.
const double kLandmarkTogetherMeters = 10;

const double _metersPerDegree = 111320;

/// For each landmark that shares its position with others (closer than
/// [kLandmarkTogetherMeters] to the first of its group), its place among
/// them: `slot` of `of`, in id order. A landmark on its own is not in the
/// map.
///
/// Marks at one position cover each other, and the one on top takes every
/// tap, so the layer sets them side by side. Sorted by latitude and
/// compared within a narrow band, so a library of thousands costs little.
Map<String, ({int slot, int of})> landmarkSlots(List<MapLandmark> landmarks) {
  final sorted = [...landmarks]
    ..sort((a, b) {
      final byLatitude = a.position.latitude.compareTo(b.position.latitude);
      return byLatitude != 0 ? byLatitude : a.id.compareTo(b.id);
    });
  const band = kLandmarkTogetherMeters / _metersPerDegree;
  final groups = <List<MapLandmark>>[];
  var oldest = 0;
  for (final landmark in sorted) {
    final here = landmark.position;
    // Groups whose first member lies further south than the band are done.
    while (oldest < groups.length &&
        here.latitude - groups[oldest].first.position.latitude > band) {
      oldest++;
    }
    List<MapLandmark>? home;
    for (var g = oldest; g < groups.length; g++) {
      final there = groups[g].first.position;
      // The short way round, so the date line does not part two neighbours.
      final east = ((here.longitude - there.longitude + 540) % 360) - 180;
      final dx =
          east * _metersPerDegree * math.cos(here.latitude * math.pi / 180);
      final dy = (here.latitude - there.latitude) * _metersPerDegree;
      if (dx * dx + dy * dy <=
          kLandmarkTogetherMeters * kLandmarkTogetherMeters) {
        home = groups[g];
        break;
      }
    }
    if (home == null) {
      groups.add([landmark]);
    } else {
      home.add(landmark);
    }
  }
  final slots = <String, ({int slot, int of})>{};
  for (final group in groups) {
    if (group.length < 2) continue;
    final ids = [for (final l in group) l.id]..sort();
    for (final (slot, id) in ids.indexed) {
      slots[id] = (slot: slot, of: ids.length);
    }
  }
  return slots;
}
