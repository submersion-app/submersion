import 'package:submersion/features/universal_import/data/services/divinglog_raw_types.dart';
import 'package:submersion/features/universal_import/data/services/import_site_location.dart';

/// Where a Diving Log dive took place: the site's [key] in the payload, and
/// the names the site is built from.
class DivingLogSiteLocation {
  const DivingLogSiteLocation({this.key, this.place, this.city, this.country});

  /// The `uddfId` of the site, or null when nothing says where the dive was.
  final String? key;
  final String? place;
  final String? city;
  final String? country;
}

/// Decides which dives of a logbook share a dive site.
///
/// Dives at one usable `Place` row share one site, whatever city and country
/// each dive carries itself (issue #6233): the site takes the country and
/// city most of its dives name. A row is usable when it has a name or
/// coordinates. Any other dive is placed by its own names.
///
/// The key is still the country, city and place names joined with a pipe and
/// lowercased, skipping any that are missing. So two `Place` rows with the
/// same names stay one site, and a dive with only text joins the row that
/// names the same place. The key lives within one import; an earlier import's
/// sites are found by name and position.
class DivingLogSiteKeys {
  DivingLogSiteKeys(this._book) {
    final divesByPlace = <int, List<DivingLogRawDive>>{};
    for (final dive in _book.dives) {
      final place = _usablePlace(dive);
      if (place != null) (divesByPlace[place.id] ??= []).add(dive);
    }
    for (final place in _book.placesById.values) {
      if (!_isUsable(place)) continue;
      _byPlaceId[place.id] = _locationOf(place, [
        ...?divesByPlace[place.id],
        // A saved place no dive visited is named by its own row.
        if (!divesByPlace.containsKey(place.id))
          DivingLogRawDive(id: 0, placeId: place.id),
      ]);
    }
    final shared = {
      for (final location in _byPlaceId.values) ?location.key: location,
    };
    // A dive with only text can spell its place the way one of these dives
    // does rather than the way the shared site ended up being named.
    for (final entry in divesByPlace.entries) {
      for (final dive in entry.value) {
        final own = _ownLocation(dive).key;
        if (own == null || shared.containsKey(own)) continue;
        _byOwnKey.putIfAbsent(own, () => _byPlaceId[entry.key]!);
      }
    }
    _byOwnKey.addAll(shared);
  }

  final DivingLogLogbook _book;
  final _byPlaceId = <int, DivingLogSiteLocation>{};
  final _byOwnKey = <String, DivingLogSiteLocation>{};

  /// The site [dive] belongs to.
  DivingLogSiteLocation locationOf(DivingLogRawDive dive) {
    final shared = _byPlaceId[_usablePlace(dive)?.id];
    if (shared != null) return shared;
    final own = _ownLocation(dive);
    return _byOwnKey[own.key] ?? own;
  }

  /// The payload key of the site [dive] belongs to, or null without one.
  String? keyFor(DivingLogRawDive dive) => locationOf(dive).key;

  DivingLogRawPlace? _usablePlace(DivingLogRawDive dive) {
    final place = _placeOf(dive);
    return place != null && _isUsable(place) ? place : null;
  }

  static bool _isUsable(DivingLogRawPlace place) =>
      _text(place.place) != null ||
      ImportSiteLocation.fix(place.latitude, place.longitude) != null;

  DivingLogSiteLocation _locationOf(
    DivingLogRawPlace place,
    List<DivingLogRawDive> dives,
  ) {
    final country = _mostNamed(
      dives.map(_countryName),
      preferred: _placeCountry(place),
    );
    // Only from dives that do not name another country, so a city is never paired
    // with a country it does not lie in.
    final city = _mostNamed([
      for (final dive in dives)
        if (_agrees(_countryName(dive), country)) _cityName(dive),
    ], preferred: place.region);
    return _location(
      place: _text(place.place) ?? _mostNamed(dives.map((d) => d.place)),
      city: city,
      country: country,
      row: place,
    );
  }

  /// Where [dive] says it was, by its own ids and text.
  DivingLogSiteLocation _ownLocation(DivingLogRawDive dive) => _location(
    place: _text(_placeOf(dive)?.place) ?? _text(dive.place),
    city: _cityName(dive),
    country: _countryName(dive),
    row: _placeOf(dive),
  );

  /// With no text at all, the row's coordinates key the site instead, through
  /// the shared coordinate name the way Shearwater's key does (#2210), so a
  /// place the diver never named keeps where it is (#2232).
  static DivingLogSiteLocation _location({
    required String? place,
    required String? city,
    required String? country,
    required DivingLogRawPlace? row,
  }) {
    final parts = [?country, ?city, ?place];
    final point = ImportSiteLocation.fix(row?.latitude, row?.longitude);
    final name = parts.isNotEmpty
        ? parts.join('|')
        : point == null
        ? null
        : ImportSiteLocation.nameFromCoordinates(
            point.latitude,
            point.longitude,
          );
    return DivingLogSiteLocation(
      key: name == null ? null : 'divinglog_site_${name.toLowerCase()}',
      place: place,
      city: city,
      country: country,
    );
  }

  DivingLogRawPlace? _placeOf(DivingLogRawDive dive) =>
      dive.placeId == null ? null : _book.placesById[dive.placeId];

  /// The dive's city id first, then the text the dive row still carries: an
  /// id naming a row the file lacks would otherwise drop the city. Last comes
  /// DiveMate's `Place.Region`, the only area name its files carry.
  String? _cityName(DivingLogRawDive dive) =>
      _text(_book.cityNamesById[dive.cityId]) ??
      _text(dive.city) ??
      _text(_placeOf(dive)?.region);

  /// The dive's own country id first, then what its `Place` row names, then
  /// the dive's text.
  String? _countryName(DivingLogRawDive dive) =>
      _text(_book.countryNamesById[dive.countryId]) ??
      _placeCountry(_placeOf(dive)) ??
      _text(dive.country);

  /// The country a `Place` row names, by its id or as text. DiveMate writes
  /// the text and has no `CountryID`; left unread, the importer looked the
  /// coordinates up instead and put an Austrian lake in Italy (#3110).
  String? _placeCountry(DivingLogRawPlace? place) =>
      _text(_book.countryNamesById[place?.countryId]) ?? _text(place?.country);

  /// The name most of [names] agree on, ignoring case, in its first spelling.
  /// On a tie [preferred] wins, then the one named first.
  static String? _mostNamed(Iterable<String?> names, {String? preferred}) {
    final counts = <String, int>{};
    final spellings = <String, String>{};
    for (final name in names.map(_text).nonNulls) {
      final key = name.toLowerCase();
      counts[key] = (counts[key] ?? 0) + 1;
      spellings.putIfAbsent(key, () => name);
    }
    if (counts.isEmpty) return null;
    final most = counts.values.reduce((a, b) => a > b ? a : b);
    final leaders = [
      for (final entry in counts.entries)
        if (entry.value == most) entry.key,
    ];
    final favourite = _text(preferred)?.toLowerCase();
    return spellings[leaders.contains(favourite) ? favourite : leaders.first];
  }

  /// Whether a dive naming [own] can lie in [country]: one that names no
  /// country contradicts nothing.
  static bool _agrees(String? own, String? country) =>
      own == null || own.toLowerCase() == country?.toLowerCase();

  static String? _text(String? value) =>
      value == null || value.trim().isEmpty ? null : value;
}
