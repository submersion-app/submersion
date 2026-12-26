import 'package:submersion/core/services/location_service.dart';
import 'package:submersion/core/text/ascii_digits.dart';
import 'package:submersion/core/util/whatsapp_uri.dart';
import 'package:submersion/features/dive_centers/domain/entities/osm_place.dart';

/// The kinds of place a dive center can be. A name also finds roads, reefs
/// and towns, which are not in here.
const _keptCategories = {
  'amenity',
  'shop',
  'club',
  'office',
  'tourism',
  'leisure',
  'craft',
  'building',
};

/// The kinds of place that are a dive business once a diving tag says so.
/// A hotel or a sports hall with the same tag is not.
const _businessCategories = {'amenity', 'shop', 'club', 'office', 'craft'};

/// Tags only a dive site carries.
const _diveSiteTags = [
  'scuba_diving:divespot',
  'scuba_diving:depth',
  'scuba_diving:maxdepth',
  'scuba_diving:entry',
];

/// Countries that write the house number before the road.
const _numberFirstCountries = {'us', 'ca', 'gb', 'ie', 'au', 'nz', 'fr'};

/// Reads the places in a Nominatim `jsonv2` search answer: dive businesses
/// first, then the others, each in the order given.
///
/// An entry that is not a place, or not a kind a dive center can be, is left
/// out rather than failing the rest.
List<OsmPlace> readOsmPlaces(List<Object?> json) {
  final places = [for (final entry in json) ?_readPlace(entry)];
  return [
    ...places.where((place) => place.isDiveBusiness),
    ...places.where((place) => !place.isDiveBusiness),
  ];
}

OsmPlace? _readPlace(Object? entry) {
  if (entry is! Map) return null;
  final category = _text(entry['category']);
  if (!_keptCategories.contains(category)) return null;
  final tags = _map(entry['extratags']);
  if (_diveSiteTags.any(tags.containsKey)) return null;
  final name =
      _text(entry['name']) ??
      _text(_text(entry['display_name'])?.split(',').first);
  if (name == null) return null;

  final address = _map(entry['address']);
  final country = _text(address['country']);
  final (latitude, longitude) = _coordinates(entry['lat'], entry['lon']);
  return OsmPlace(
    name: name,
    isDiveBusiness: _isDiveBusiness(category!, _text(entry['type']), tags),
    street: _street(address),
    city: _firstText(address, const [
      'city',
      'town',
      'village',
      'municipality',
    ]),
    stateProvince: ['state', 'province', 'region']
        .map((key) => _text(address[key]))
        .map((region) => normalizeGeocodedRegion(region, country: country))
        .nonNulls
        .firstOrNull,
    postalCode: _text(address['postcode']),
    country: country,
    latitude: latitude,
    longitude: longitude,
    phone: _firstOfList(tags, const [
      'phone',
      'contact:phone',
      'contact:mobile',
    ]),
    // `yes` says only that the place is on WhatsApp.
    whatsapp: _firstOfList(
      tags,
      const ['contact:whatsapp', 'whatsapp'],
      where: (v) =>
          _anyDigit.hasMatch(asciiDigits(v)) || whatsAppUri(v) != null,
    ),
    email: _firstOfList(tags, const ['email', 'contact:email']),
    website: _firstOfList(tags, const [
      'website',
      'contact:website',
      'url',
    ], separator: _nextWebsite),
    openingHours: _text(tags['opening_hours']),
  );
}

bool _isDiveBusiness(
  String category,
  String? type,
  Map<Object?, Object?> tags,
) {
  if (category == 'amenity' && type == 'dive_centre') return true;
  if ((category == 'shop' || category == 'club') && type == 'scuba_diving') {
    return true;
  }
  if (!_businessCategories.contains(category)) return false;
  final sports = _text(tags['sport'])?.split(';').map((s) => s.trim());
  return (sports?.contains('scuba_diving') ?? false) ||
      tags.keys.any((key) => key is String && key.startsWith('scuba_diving:'));
}

String? _street(Map<Object?, Object?> address) {
  final road = _text(address['road']);
  final number = _text(address['house_number']);
  if (road == null || number == null) return road;
  final country = _text(address['country_code'])?.toLowerCase();
  return _numberFirstCountries.contains(country)
      ? '$number $road'
      : '$road $number';
}

/// Both coordinates, or neither when either is missing or off the globe.
(double?, double?) _coordinates(Object? latitude, Object? longitude) {
  final lat = double.tryParse('$latitude');
  final lon = double.tryParse('$longitude');
  // Written so that NaN fails it.
  final valid =
      lat != null && lon != null && lat.abs() <= 90 && lon.abs() <= 180;
  return valid ? (lat, lon) : (null, null);
}

Map<Object?, Object?> _map(Object? value) => value is Map ? value : const {};

/// [value] trimmed, or null when it is not text or is blank.
String? _text(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

String? _firstText(Map<Object?, Object?> from, List<String> keys) =>
    keys.map((key) => _text(from[key])).nonNulls.firstOrNull;

/// The semicolon between two websites. One inside a web address is part of
/// it, so it counts only at a space, the end, or the start of an address.
final RegExp _nextWebsite = RegExp(
  r';(?=\s|$|https?://|[^\s/?#=;.]+(?:\.[^\s/?#=;.]+)+(?:[/?#;\s]|$))',
  caseSensitive: false,
);

final RegExp _anyDigit = RegExp(r'\d');

/// The first value under the first of [keys] that has one: OpenStreetMap
/// lists several values of a tag separated by semicolons. One that [where]
/// refuses is passed over.
String? _firstOfList(
  Map<Object?, Object?> from,
  List<String> keys, {
  Pattern separator = ';',
  bool Function(String value)? where,
}) => keys
    .expand((key) => _text(from[key])?.split(separator) ?? const <String>[])
    .map(_text)
    .nonNulls
    .where(where ?? (_) => true)
    .firstOrNull;
