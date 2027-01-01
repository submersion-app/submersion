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

  /// Whether the water holds the position. False when it is only the
  /// nearest: the sea table reaches a few kilometres inland, and
  /// OpenStreetMap answers with the closest feature when none holds the
  /// point.
  final bool contained;

  /// For a sea: whether OpenStreetMap was asked too and has no lake or
  /// river there. The table's outlines are coarse and take in some inland
  /// water, so a sea alone is never certain.
  final bool confirmed;

  /// Whether this may be written without the diver seeing it first.
  bool get isCertain => contained && (!isSea || confirmed);

  /// Whether asking OpenStreetMap could make this sea certain.
  bool get canBeConfirmed => isSea && contained && !confirmed && type != null;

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
  // The IJsselmeer and Markermeer, in the North Sea.
  (52.2, 5.05, 53.05, 5.95),
  // The lakes and bayous of Louisiana, in the Gulf of Mexico.
  (29.8, -93.5, 30.5, -89.8),
  // The Chesapeake Bay and the Hudson River.
  (37, -76.6, 39.7, -75.9),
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
  final tags = json['extratags'];
  final water = switch (tags is Map ? tags['salt'] : null) {
    'yes' => WaterType.salt,
    'no' => WaterType.fresh,
    _ => null,
  };
  if (water == null) return null;
  return WaterEvidence(
    type: water,
    isSea: false,
    contained: _outlineHolds(json['geojson'], latitude, longitude) ?? false,
  );
}

/// [sea] after OpenStreetMap answered [json] for the same position: a tagged
/// feature that holds it speaks instead, a lake or river leaves the kind of
/// water open unless its outline shows that it does not hold the position,
/// and anything else confirms the sea. A river often comes as a line, which
/// shows nothing.
WaterEvidence confirmSea(
  WaterEvidence sea,
  Map<String, dynamic> json,
  double latitude,
  double longitude,
) {
  final tagged = waterEvidenceOfFeature(json, latitude, longitude);
  if (tagged != null && tagged.contained) return tagged;
  final maybeInland =
      _isLakeOrRiver(json) &&
      _outlineHolds(json['geojson'], latitude, longitude) != false;
  return WaterEvidence(
    type: maybeInland ? null : sea.type,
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

/// Whether a GeoJSON polygon holds the point, outside its holes (a lake's
/// islands). Null for a line, a point or anything unreadable, which cannot
/// say.
bool? _outlineHolds(Object? geojson, double latitude, double longitude) {
  if (geojson is! Map) return null;
  final coordinates = geojson['coordinates'];
  if (coordinates is! List) return null;
  final polygons = switch (geojson['type']) {
    'Polygon' => [coordinates],
    'MultiPolygon' => coordinates,
    _ => const <Object?>[],
  };
  if (polygons.isEmpty) return null;
  var unreadable = false;
  for (final rings in polygons) {
    final held = rings is List
        ? [for (final ring in rings) _ringHolds(ring, latitude, longitude)]
        : const <bool?>[];
    if (held.isEmpty || held.contains(null)) {
      unreadable = true;
    } else if (held.first! && !held.skip(1).contains(true)) {
      return true;
    }
  }
  return unreadable ? null : false;
}

/// Ray casting over one GeoJSON ring of `[longitude, latitude]` pairs; null
/// when it is not one.
bool? _ringHolds(Object? ring, double latitude, double longitude) {
  if (ring is! List) return null;
  final points = <(double, double)>[];
  for (final pair in ring) {
    if (pair case [final num x, final num y, ...]) {
      points.add((x.toDouble(), y.toDouble()));
    } else {
      return null;
    }
  }
  if (points.length < 4) return null;
  var inside = false;
  var (px, py) = points.last;
  for (final (x, y) in points) {
    if ((y > latitude) != (py > latitude) &&
        longitude < (px - x) * (latitude - y) / (py - y) + x) {
      inside = !inside;
    }
    (px, py) = (x, y);
  }
  return inside;
}
