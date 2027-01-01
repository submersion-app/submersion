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

  @override
  bool operator ==(Object other) =>
      other is WaterEvidence &&
      other.type == type &&
      other.isSea == isSea &&
      other.contained == contained;

  @override
  int get hashCode => Object.hash(type, isSea, contained);

  @override
  String toString() =>
      'WaterEvidence(type: $type, isSea: $isSea, contained: $contained)';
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

/// What the sea at a position says about its water.
WaterEvidence waterEvidenceOfSea(SeaAreaHit hit) {
  final name = hit.area.name;
  return WaterEvidence(
    type: _mixedSeas.contains(name)
        ? null
        : _brackishSeas.contains(name)
        ? WaterType.brackish
        : WaterType.salt,
    isSea: true,
    contained: hit.contained,
  );
}

/// What a natural-layer answer from Nominatim, asked with `extratags=1`,
/// says about the water at [latitude], [longitude]; null when it is no
/// water feature or carries no `salt=yes` or `salt=no`.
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
      osmClass == 'water' ||
      osmClass == 'waterway' ||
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
    contained: _boxHolds(json['boundingbox'], latitude, longitude),
  );
}

/// Whether Nominatim's `[south, north, west, east]` holds the point; false
/// for anything that is not such a box.
bool _boxHolds(Object? box, double latitude, double longitude) {
  if (box is! List || box.length != 4) return false;
  final edges = [for (final edge in box) double.tryParse('$edge')];
  if (edges case [final south?, final north?, final west?, final east?]) {
    return latitude >= south &&
        latitude <= north &&
        longitude >= west &&
        longitude <= east;
  }
  return false;
}
