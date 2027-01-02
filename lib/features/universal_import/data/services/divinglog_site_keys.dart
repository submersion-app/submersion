import 'package:submersion/core/geography/country_code.dart';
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
/// coordinates; one with coordinates alone is a site per name its dives give
/// it, and a dive that gives none goes with most of the others. Any other
/// dive is placed by its own names.
///
/// The key is still the country, city and place names joined with a pipe and
/// lowercased, skipping any that are missing. Where no place is named, a
/// row's coordinates stand in for it. So two `Place` rows with the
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
      // A saved place no dive visited is named by its own row.
      final dives =
          divesByPlace[place.id] ??
          [DivingLogRawDive(id: 0, placeId: place.id)];
      final fallback = _mostNamed(dives.map((d) => d.place));
      final byName = <String?, List<DivingLogRawDive>>{};
      for (final dive in dives) {
        final name = _nameAt(place, dive) ?? _nameAt(place, null, fallback);
        (byName[name] ??= []).add(dive);
      }
      for (final MapEntry(key: name, value: group) in byName.entries) {
        _byPlace[(place.id, name)] = _locationOf(place, group);
      }
      _byPlace.putIfAbsent((
        place.id,
        null,
      ), () => _byPlace[(place.id, _nameAt(place, null, fallback))]!);
    }
    final shared = {
      for (final location in _byPlace.values) ?location.key: location,
    };
    // A dive with only text can spell its place the way one of these dives
    // does rather than the way the shared site ended up being named.
    // Only one that names the place: a city alone can hold any site. And not
    // in another country than the site's: a dive with only text that says so
    // as well has no row to prove it was at this site and not at one of the
    // same name over there.
    for (final dive in divesByPlace.values.expand((dives) => dives)) {
      final own = _ownLocation(dive);
      if (own.place == null || shared.containsKey(own.key)) continue;
      final site = _sharedLocation(dive)!;
      if (!_agrees(own.country, site.country)) continue;
      _byOwnKey.putIfAbsent(own.key!, () => site);
    }
    _byOwnKey.addAll(shared);
  }

  final DivingLogLogbook _book;

  /// By `Place` row and, for a row without a name, the name its dives give it.
  final _byPlace = <(int, String?), DivingLogSiteLocation>{};
  final _byOwnKey = <String, DivingLogSiteLocation>{};

  /// The site [dive] belongs to.
  DivingLogSiteLocation locationOf(DivingLogRawDive dive) {
    final shared = _sharedLocation(dive);
    if (shared != null) return shared;
    final own = _ownLocation(dive);
    return _byOwnKey[own.key] ?? own;
  }

  DivingLogSiteLocation? _sharedLocation(DivingLogRawDive dive) {
    final place = _usablePlace(dive);
    if (place == null) return null;
    return _byPlace[(place.id, _nameAt(place, dive))];
  }

  /// What tells the sites at [place] apart: nothing when the row has a name,
  /// else the name [dive] (or [fallback]) gives it.
  static String? _nameAt(
    DivingLogRawPlace place,
    DivingLogRawDive? dive, [
    String? fallback,
  ]) => _text(place.place) != null
      ? null
      : _text(dive?.place ?? fallback)?.toLowerCase();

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

  /// Without a place name, the row's coordinates stand in for it, through the
  /// shared coordinate name the way Shearwater's key does (#2210), so a place
  /// the diver never named keeps where it is (#2232). A city or country does
  /// not replace them: it can hold any number of such places.
  static DivingLogSiteLocation _location({
    required String? place,
    required String? city,
    required String? country,
    required DivingLogRawPlace? row,
  }) {
    final point = ImportSiteLocation.fix(row?.latitude, row?.longitude);
    final spot =
        place ??
        (point == null
            ? null
            : ImportSiteLocation.nameFromCoordinates(
                point.latitude,
                point.longitude,
              ));
    final parts = [?country, ?city, ?spot];
    return DivingLogSiteLocation(
      key: parts.isEmpty
          ? null
          : 'divinglog_site_${parts.join('|').toLowerCase()}',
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
  /// country contradicts nothing, nor does one that spells it otherwise or in
  /// another language.
  static bool _agrees(String? own, String? country) {
    if (own == null) return true;
    if (country == null) return false;
    if (own.trim().toLowerCase() == country.trim().toLowerCase()) return true;
    final code = countryCodeFor(own);
    return code != null && code == countryCodeFor(country);
  }

  static String? _text(String? value) =>
      value == null || value.trim().isEmpty ? null : value;
}
