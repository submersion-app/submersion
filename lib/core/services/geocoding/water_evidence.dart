import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/geocoding/sea_area_index.dart';

/// What a position says about the kind of water there (issue #6387): a sea
/// from the bundled table, or the `salt` tag of a water feature on
/// OpenStreetMap.
///
/// Only evidence. What it means for a site also depends on the site's types
/// (see `suggestWaterType`).
class WaterEvidence {
  const WaterEvidence({
    required this.type,
    required this.isSea,
    required this.contained,
    this.confirmed = false,
  });

  /// The kind of water, or null for a sea whose water has no one kind
  /// ([_mixedSeas]).
  final WaterType? type;

  /// Whether a sea answered, rather than a tagged feature.
  final bool isSea;

  /// Whether the water is known to hold the position. False when it is only
  /// the nearest: the sea table reaches a few kilometres inland, and
  /// OpenStreetMap answers with the closest feature when none holds the
  /// point. Also false for a feature whose outline was not asked for yet.
  final bool contained;

  /// For a sea: whether OpenStreetMap was asked too and has no lake or
  /// river there. The table's outlines are coarse and take in some inland
  /// water, so a sea alone is never certain.
  final bool confirmed;

  /// Whether this may be written without the diver seeing it first.
  bool get isCertain => contained && (!isSea || confirmed);

  /// Whether asking OpenStreetMap could say more: whether a lake speaks
  /// instead of this sea, near or of no one kind as it may be, or whether
  /// this feature's outline holds the position.
  bool get canBeConfirmed => isSea ? !confirmed : !contained;

  @override
  bool operator ==(Object other) =>
      other is WaterEvidence &&
      other.type == type &&
      other.isSea == isSea &&
      other.contained == contained &&
      other.confirmed == confirmed;

  @override
  int get hashCode => Object.hash(type, isSea, contained, confirmed);

  @override
  String toString() =>
      'WaterEvidence(type: $type, isSea: $isSea, contained: $contained, '
      'confirmed: $confirmed)';
}

/// The seas of the bundled table with brackish surface water, by the
/// table's English names.
///
/// The Baltic and its gulfs: surface salinity of about 2 to 6 in the
/// gulfs, 1 in the innermost Gulf of Finland
/// (https://esd.copernicus.org/articles/13/373/2022/). The Black Sea: 17
/// to 18, against 32 to 38 in the ocean; the Sea of Azov is fresher still
/// (https://www.fao.org/4/n7372e/N7372E02.htm).
const Set<String> _brackishSeas = {
  'Baltic Sea',
  'Gulf of Bothnia',
  'Gulf of Finland',
  'Gulf of Riga',
  'Black Sea',
  'Sea of Azov',
};

/// Seas where brackish or river water meets ocean water, so the position
/// alone does not say which a dive is in.
const Set<String> _mixedSeas = {
  'Kattegat',
  'Sea of Marmara',
  'Rio de la Plata',
};

/// Every sea named above, for the test that holds them to the table.
Set<String> get classifiedSeaNames => {..._brackishSeas, ..._mixedSeas};

/// Inland and mixed waters that lie inside a sea of the bundled table, as
/// `[south, west, north, east]`. Found by asking the table about the
/// fresh-water sites of the built-in catalogue and about large lakes near a
/// coast. A little sea inside a box only loses its suggestion.
const List<(double, double, double, double)> _notTheSea = [
  // Lake Ladoga, the Neva and Lake Onega, in the Gulf of Finland.
  (60.35, 29.5, 63, 36.5),
  (59.5, 30.35, 60.35, 36.5),
  // The St. Lawrence River as far as Quebec.
  (45, -74.5, 47.2, -70.5),
  // Lake Maracaibo and the Panama Canal's Gatun Lake, in the Caribbean.
  (8.9, -72.3, 10.7, -70.9),
  (9, -80.1, 9.27, -79.6),
  // The IJsselmeer, Markermeer and IJmeer, and the Hollands Diep with the
  // east of the Haringvliet, in the North Sea.
  (52.2, 4.95, 53.1, 5.95),
  (51.66, 4.2, 51.87, 4.85),
  // The lakes and bayous of Louisiana, in the Gulf of Mexico.
  (29.8, -93.5, 30.5, -89.8),
  // The Chesapeake Bay with its rivers, the Delaware above its bay, and the
  // Hudson River.
  (37, -77.5, 39.7, -75.9),
  (39.5, -75.65, 40.25, -74.7),
  (40.9, -74.05, 42.8, -73.85),
  // The Lagoa dos Patos and the mouth of the Amazon.
  (-32, -51.9, -30, -50.8),
  (-2.5, -52.5, 0, -50),
];

bool _isInlandWater(double latitude, double longitude) => _notTheSea.any((box) {
  final (south, west, north, east) = box;
  return latitude >= south &&
      latitude <= north &&
      longitude >= west &&
      longitude <= east;
});

/// What the sea the table found at [latitude], [longitude] says about its
/// water.
WaterEvidence waterEvidenceOfSea(
  SeaAreaHit hit,
  double latitude,
  double longitude,
) {
  final name = hit.area.name;
  final unknown =
      _mixedSeas.contains(name) || _isInlandWater(latitude, longitude);
  return WaterEvidence(
    type: unknown
        ? null
        : _brackishSeas.contains(name)
        ? WaterType.brackish
        : WaterType.salt,
    isSea: true,
    contained: hit.contained,
  );
}

/// What a natural-layer answer from Nominatim, asked with the feature's tags
/// and outline, says about the water at [latitude], [longitude]; null when
/// it is no water feature or carries no `salt=yes` or `salt=no`.
///
/// A missing tag says nothing: salt lakes without one exist.
WaterEvidence? waterEvidenceOfFeature(
  Map<String, dynamic> json,
  double latitude,
  double longitude,
) {
  final osmClass = json['class'];
  final type = json['type'];
  final isWater =
      _isLakeOrRiver(json) ||
      (osmClass == 'natural' && (type == 'bay' || type == 'strait'));
  if (!isWater) return null;
  final water = _saltTagOf(json);
  if (water == null) return null;
  return WaterEvidence(
    type: water,
    isSea: false,
    contained: _outlineHolds(json['geojson'], latitude, longitude),
  );
}

WaterType? _saltTagOf(Map<String, dynamic> json) {
  final tags = json['extratags'];
  return switch (tags is Map ? tags['salt'] : null) {
    'yes' => WaterType.salt,
    'no' => WaterType.fresh,
    _ => null,
  };
}

/// Whether [confirmSea] needs the outline of the feature in [json], which
/// costs a second and much larger answer: for a lake or river, and for a
/// bay tagged as fresh. Anything else leaves the sea standing either way.
bool outlineDecides(Map<String, dynamic> json) =>
    _isLakeOrRiver(json) || _saltTagOf(json) == WaterType.fresh;

/// [sea] after OpenStreetMap answered [json] for the same position: a tagged
/// feature that holds it speaks instead, a lake or river leaves the kind of
/// water open unless its outline shows that it does not hold the position,
/// and anything else confirms the sea. A river often comes as a line, which
/// shows nothing.
///
/// `salt=yes` only says that the water is not fresh, and brackish water is
/// tagged with it too, so it speaks only where the sea itself is salt.
WaterEvidence confirmSea(
  WaterEvidence sea,
  Map<String, dynamic> json,
  double latitude,
  double longitude,
) {
  final feature = waterEvidenceOfFeature(json, latitude, longitude);
  final tagged = feature != null && feature.contained ? feature : null;
  final notFresh = tagged?.type == WaterType.salt;
  if (tagged != null && (!notFresh || sea.type == WaterType.salt)) {
    return tagged;
  }
  final maybeInland =
      _isLakeOrRiver(json) &&
      !_outlineRulesOut(json['geojson'], latitude, longitude);
  return WaterEvidence(
    type: maybeInland && !notFresh ? null : sea.type,
    isSea: true,
    contained: sea.contained,
    confirmed: !maybeInland,
  );
}

/// Whether [json] is inland water, rather than a bay or strait.
bool _isLakeOrRiver(Map<String, dynamic> json) =>
    json['class'] == 'water' ||
    json['class'] == 'waterway' ||
    (json['class'] == 'natural' && json['type'] == 'water');

/// How far, in degrees, Nominatim may move an outline when it simplifies it:
/// about a hundred metres.
const double naturalOutlineTolerance = 0.001;

/// How close to an outline a position still counts as possibly inside: the
/// simplified shore may be off by [naturalOutlineTolerance], and a dive is
/// often recorded on the shore rather than in the water.
const double _shoreMargin = 2 * naturalOutlineTolerance;

/// Whether an outline holds the point, outside its holes (a lake's islands).
/// False for a line, a point or anything unreadable, which cannot say.
bool _outlineHolds(Object? geojson, double latitude, double longitude) =>
    _polygonsOf(geojson).any(
      (rings) =>
          rings != null &&
          _ringHolds(rings.first, latitude, longitude) &&
          !rings.skip(1).any((hole) => _ringHolds(hole, latitude, longitude)),
    );

/// Whether an outline shows that the feature does not hold the point. Not
/// for a point near its shore ([_shoreMargin]), on an island in it, or when
/// any part of the outline cannot be read.
bool _outlineRulesOut(Object? geojson, double latitude, double longitude) {
  final polygons = _polygonsOf(geojson);
  return polygons.isNotEmpty &&
      polygons.every(
        (rings) =>
            rings != null &&
            !_ringHolds(rings.first, latitude, longitude) &&
            !_ringIsNear(rings.first, latitude, longitude),
      );
}

/// One closed line of an outline, as `(longitude, latitude)` points.
typedef _Ring = List<(double, double)>;

/// The polygons of a GeoJSON geometry, each as its rings with the outer one
/// first, and null for a polygon that cannot be read. Empty for any other
/// geometry.
List<List<_Ring>?> _polygonsOf(Object? geojson) {
  if (geojson is! Map) return const [];
  final coordinates = geojson['coordinates'];
  if (coordinates is! List) return const [];
  final polygons = switch (geojson['type']) {
    'Polygon' => [coordinates],
    'MultiPolygon' => coordinates,
    _ => const <Object?>[],
  };
  return [for (final rings in polygons) _ringsOf(rings)];
}

List<_Ring>? _ringsOf(Object? rings) {
  if (rings is! List || rings.isEmpty) return null;
  final read = <_Ring>[];
  for (final ring in rings) {
    final points = _ringOf(ring);
    if (points == null) return null;
    read.add(points);
  }
  return read;
}

_Ring? _ringOf(Object? ring) {
  if (ring is! List || ring.length < 4) return null;
  final points = <(double, double)>[];
  for (final pair in ring) {
    if (pair case [final num x, final num y, ...]) {
      points.add((x.toDouble(), y.toDouble()));
    } else {
      return null;
    }
  }
  return points;
}

/// Ray casting over one ring.
bool _ringHolds(_Ring ring, double latitude, double longitude) {
  var inside = false;
  var (px, py) = ring.last;
  for (final (x, y) in ring) {
    if ((y > latitude) != (py > latitude) &&
        longitude < (px - x) * (latitude - y) / (py - y) + x) {
      inside = !inside;
    }
    (px, py) = (x, y);
  }
  return inside;
}

/// Whether the point lies within [_shoreMargin] of one ring, measured in
/// degrees as the simplification is.
bool _ringIsNear(_Ring ring, double latitude, double longitude) {
  var (px, py) = ring.last;
  for (final (x, y) in ring) {
    final (dx, dy) = (x - px, y - py);
    final length = dx * dx + dy * dy;
    final along = length == 0
        ? 0.0
        : (((longitude - px) * dx + (latitude - py) * dy) / length).clamp(
            0.0,
            1.0,
          );
    final (ox, oy) = (
      longitude - (px + along * dx),
      latitude - (py + along * dy),
    );
    if (ox * ox + oy * oy <= _shoreMargin * _shoreMargin) return true;
    (px, py) = (x, y);
  }
  return false;
}
