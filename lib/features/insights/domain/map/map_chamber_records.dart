import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/features/safety/domain/entities/emergency_info.dart';

/// The rules of the Insights map's Emergency chambers layer (issue #6306):
/// which chambers are drawn for the diver's sites, and the distance rings
/// around them. Straight-line distance throughout, never travel time.

/// Great-circle distance. Haversine, not the library's default: that one
/// can fail to converge for two points nearly opposite each other, and
/// every site is measured against every chamber in the world.
const Distance _distance = Distance(
  roundResult: false,
  calculator: Haversine(),
);

const double _metersPerMile = 1609.344;

/// The ring distances, nearest first, in each distance unit.
const List<double> kChamberRingsKm = [50, 100, 250];
const List<double> kChamberRingsMiles = [30, 60, 150];

/// The ring distances in the diver's [unit], as that unit's own numbers.
List<double> chamberRingDistances(DistanceUnit unit) =>
    unit == DistanceUnit.miles ? kChamberRingsMiles : kChamberRingsKm;

/// The ring radii in metres for a diver who reads distances in [unit].
List<double> chamberRingMeters(DistanceUnit unit) => unit == DistanceUnit.miles
    ? [for (final miles in kChamberRingsMiles) miles * _metersPerMile]
    : [for (final km in kChamberRingsKm) km * 1000];

/// Whether [chamber] gets rings: one the diver added, or a listed one that
/// treats diving injuries or is a hospital hyperbaric unit. An elective
/// clinic nearby must never look like help.
bool chamberTreatsDivers(EmergencyChamber chamber) =>
    !chamber.isBuiltIn ||
    chamber.capability == ChamberCapability.divingEmergency ||
    chamber.capability == ChamberCapability.hyperbaricUnit;

/// A chamber on the map, with the nearest of the diver's sites.
@immutable
class MapChamber {
  const MapChamber({
    required this.chamber,
    required this.position,
    required this.treatsDivers,
    this.nearestSite,
    this.nearestSiteMeters,
  });

  final EmergencyChamber chamber;
  final LatLng position;
  final bool treatsDivers;

  /// Null when the diver has no site to measure from.
  final MapSitePoint? nearestSite;
  final double? nearestSiteMeters;

  String get key => chamber.id;
}

/// The chambers to draw and what the legend says about the rest.
@immutable
class MapChambers {
  const MapChambers({
    required this.chambers,
    required this.noPosition,
    required this.sitesBeyond,
    required this.siteCount,
  });

  static const empty = MapChambers(
    chambers: [],
    noPosition: 0,
    sitesBeyond: 0,
    siteCount: 0,
  );

  final List<MapChamber> chambers;

  /// Chambers with no usable position.
  final int noPosition;

  /// Sites farther than the outer ring from every chamber that treats
  /// divers.
  final int sitesBeyond;

  /// The sites that were measured from.
  final int siteCount;
}

LatLng? _positionOf(EmergencyChamber chamber) {
  final lat = chamber.latitude, lon = chamber.longitude;
  if (lat == null || lon == null) return null;
  if (!lat.isFinite || !lon.isFinite) return null;
  if (lat < -90 || lat > 90 || lon < -180 || lon > 180) return null;
  return LatLng(lat, lon);
}

/// Which of [chambers] the map draws for [sites], the sites the diver has
/// a stake in. A chamber is drawn when any of these holds:
///
/// * it is within [outerMeters] of a site;
/// * it is the nearest chamber that treats divers to some site, however
///   far away, so a remote site is never left with nothing;
/// * the diver added it.
///
/// [chambers] is the list the emergency card uses, without the ones the
/// diver hid, so hiding the nearest promotes the next.
MapChambers selectMapChambers({
  required List<EmergencyChamber> chambers,
  required List<MapSitePoint> sites,
  required double outerMeters,
}) {
  final placed = <(EmergencyChamber, LatLng)>[];
  var noPosition = 0;
  for (final chamber in chambers) {
    final position = _positionOf(chamber);
    if (position == null) {
      noPosition++;
    } else {
      placed.add((chamber, position));
    }
  }

  final drawn = <String>{
    for (final (chamber, _) in placed)
      if (!chamber.isBuiltIn) chamber.id,
  };
  final nearestSite = <String, (MapSitePoint, double)>{};
  var sitesBeyond = 0;
  for (final site in sites) {
    String? nearestTreating;
    var nearestTreatingMeters = double.infinity;
    for (final (chamber, position) in placed) {
      final meters = _distance(site.position, position);
      if (meters <= outerMeters) drawn.add(chamber.id);
      final known = nearestSite[chamber.id];
      if (known == null || meters < known.$2) {
        nearestSite[chamber.id] = (site, meters);
      }
      if (meters < nearestTreatingMeters && chamberTreatsDivers(chamber)) {
        nearestTreating = chamber.id;
        nearestTreatingMeters = meters;
      }
    }
    if (nearestTreating != null) drawn.add(nearestTreating);
    if (nearestTreatingMeters > outerMeters) sitesBeyond++;
  }

  final result = [
    for (final (chamber, position) in placed)
      if (drawn.contains(chamber.id))
        MapChamber(
          chamber: chamber,
          position: position,
          treatsDivers: chamberTreatsDivers(chamber),
          nearestSite: nearestSite[chamber.id]?.$1,
          nearestSiteMeters: nearestSite[chamber.id]?.$2,
        ),
  ]..sort((a, b) => a.key.compareTo(b.key));
  return MapChambers(
    chambers: result,
    noPosition: noPosition,
    sitesBeyond: sitesBeyond,
    siteCount: sites.length,
  );
}

/// A ring of [radiusMeters] around [centre] as lines to draw: one closed
/// line, or several when the ring crosses the date line. Each piece then
/// ends exactly on it, so no line is drawn the long way round the world and
/// the map's copies of the world join the pieces up.
List<List<LatLng>> chamberRingLines(
  LatLng centre,
  double radiusMeters, {
  int segments = 72,
}) {
  // The library takes a bearing between -180 and 180.
  double bearing(int i) {
    final degrees = i * 360 / segments;
    return degrees > 180 ? degrees - 360 : degrees;
  }

  // Longitudes come back continuous from the centre's, so a ring near the
  // date line runs past 180 instead of jumping to the other side.
  final ring = [
    for (var i = 0; i <= segments; i++)
      _distance.offset(centre, radiusMeters, bearing(i)),
  ];
  // The last point is the first again; make it exactly so.
  ring[segments] = ring[0];

  // Which copy of the world a longitude falls in: 0 for -180 up to 180.
  int world(double longitude) => ((longitude + 180) / 360).floor();
  LatLng inWorld(double latitude, double longitude, int k) =>
      LatLng(latitude, (longitude - 360.0 * k).clamp(-180.0, 180.0));

  final lines = <List<LatLng>>[];
  var k = world(ring[0].longitude);
  var current = <LatLng>[inWorld(ring[0].latitude, ring[0].longitude, k)];
  for (var i = 1; i < ring.length; i++) {
    final from = ring[i - 1], to = ring[i];
    final next = world(to.longitude);
    if ((to.longitude - from.longitude).abs() > 180) {
      // No step of a ring spans half the world: this ring encloses a pole
      // and has come round to the far side. End the piece here and start
      // another, so nothing is drawn across the map.
      lines.add(current);
      k = next;
      current = <LatLng>[];
    } else if (next != k) {
      // Crossing: find the latitude at the line, end this piece there and
      // start the next on the other side.
      final edge = -180.0 + 360.0 * (next > k ? next : k);
      final span = to.longitude - from.longitude;
      final t = span == 0 ? 0.0 : (edge - from.longitude) / span;
      final latitude = from.latitude + (to.latitude - from.latitude) * t;
      current.add(inWorld(latitude, edge, k));
      lines.add(current);
      k = next;
      current = [inWorld(latitude, edge, k)];
    }
    current.add(inWorld(to.latitude, to.longitude, k));
  }
  lines.add(current);
  // A ring that crossed starts and ends mid-piece: join the last piece to
  // the first, so each piece runs from one crossing to the next. Only when
  // it ended in the copy of the world it began in, and where the join is a
  // step and not a leap: a ring round a pole is left as its pieces.
  if (lines.length > 1) {
    final first = lines.first, last = lines.last;
    final joins =
        first.isNotEmpty &&
        last.isNotEmpty &&
        (first.first.longitude - last.last.longitude).abs() <= 180;
    if (joins) {
      lines.removeAt(0);
      last.addAll(first.skip(1));
    }
  }
  return [
    for (final line in lines)
      if (line.length > 1) line,
  ];
}
