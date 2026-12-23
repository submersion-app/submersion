import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/tracks/domain/tracks_query.dart';

/// What the Insights map's track, route and trip layers read (issue #6086):
/// light values, never track or trip entities.

/// The most GPS tracks the map draws: the Tracks overview's own limit.
/// Each line is a blob to decode, and on a cold cache a simplification
/// isolate to spawn, which is what that limit was measured against.
const int kMapTrackLimit = kTracksOverviewLimit;

/// A GPS track to draw: its identity and its trimmed window. Its line comes
/// from the geometry cache, by id.
class MapTrackRef {
  const MapTrackRef({
    required this.id,
    this.name,
    required this.start,
    required this.end,
  });

  final String id;

  /// The diver's label for it, when they gave one.
  final String? name;

  /// The recording window as trimmed, wall clock as UTC.
  final DateTime start;
  final DateTime end;

  Duration get duration => end.difference(start);
}

/// The tracks in scope to draw, newest first and capped, and how many were
/// in scope in all.
class MapTracks {
  const MapTracks(this.tracks, this.total);

  static const empty = MapTracks([], 0);

  final List<MapTrackRef> tracks;
  final int total;

  /// How many the cap left out.
  int get dropped => total - tracks.length;
}

/// A position along a line, for a layer's frame points and glyphs.
typedef MapLine = List<LatLng>;

/// The most underwater tracks the map draws, for the same reason as
/// [kMapTrackLimit]: each is a blob of samples to decode and correct.
const int kMapRouteLimit = kTracksOverviewLimit;

/// The width of the coverage band along an underwater track: 5 m to either
/// side. Fixed and stated in the legend, rather than read from each dive's
/// visibility, which most dives lack.
const double kCoverageWidthMeters = 10;

/// An underwater track to draw: its identity, what its card says and where
/// it is anchored. Its line comes from the track itself, by id.
class MapRouteRef {
  const MapRouteRef({
    required this.id,
    this.name,
    required this.start,
    this.distanceMeters,
    this.maxDepthMeters,
    required this.anchor,
  });

  final String id;

  /// The diver's label, else the file it came from.
  final String? name;
  final DateTime start;
  final double? distanceMeters;
  final double? maxDepthMeters;

  /// Where the track's origin sits on the map.
  final LatLng anchor;
}

/// The underwater tracks in scope that have a position, newest first and
/// capped; how many had one in all; and how many have none, which the map
/// cannot draw.
class MapRoutes {
  const MapRoutes(this.routes, this.total, this.unanchored);

  static const empty = MapRoutes([], 0, 0);

  final List<MapRouteRef> routes;
  final int total;
  final int unanchored;

  /// How many the cap left out.
  int get dropped => total - routes.length;
}

/// The middle of [points] on the globe: the mean of their directions from
/// the Earth's centre, so sites either side of the date line average to the
/// date line and not to Greenwich. Null with no points, or when they
/// cancel out (two antipodes), where any middle would be arbitrary.
LatLng? mapCentre(List<LatLng> points) {
  if (points.isEmpty) return null;
  if (points.length == 1) return points.first;
  var x = 0.0, y = 0.0, z = 0.0;
  for (final p in points) {
    final lat = p.latitudeInRad, lon = p.longitudeInRad;
    x += math.cos(lat) * math.cos(lon);
    y += math.cos(lat) * math.sin(lon);
    z += math.sin(lat);
  }
  final length = math.sqrt(x * x + y * y + z * z);
  if (length < 1e-9) return null;
  return LatLng(
    math.asin((z / length).clamp(-1.0, 1.0)) * 180 / math.pi,
    math.atan2(y, x) * 180 / math.pi,
  );
}

/// A trip to draw: what its card says, where its dives were and the route
/// its itinerary scheduled.
class MapTrip {
  const MapTrip({
    required this.id,
    required this.name,
    this.start,
    this.end,
    required this.type,
    this.vesselName,
    required this.divesInScope,
    required this.sitePoints,
    required this.routeStops,
  });

  final String id;
  final String name;
  final DateTime? start;
  final DateTime? end;
  final TripType type;

  /// The boat, for a liveaboard that names one.
  final String? vesselName;

  /// How many of its dives the Insights filter keeps, side trips' included.
  final int divesInScope;

  /// The positions of the sites of those dives, once each.
  final List<LatLng> sitePoints;

  /// Embark port, itinerary days in order, disembark port: those that have
  /// a position.
  final List<LatLng> routeStops;

  /// Where the trip's name sits: the middle of its dive sites, else of its
  /// route stops; null when it has neither and cannot be placed.
  LatLng? get labelPoint => mapCentre(sitePoints) ?? mapCentre(routeStops);
}

/// The trips in scope the map can place, and how many it cannot.
class MapTrips {
  const MapTrips(this.trips, this.unplaced);

  static const empty = MapTrips([], 0);

  final List<MapTrip> trips;
  final int unplaced;
}
