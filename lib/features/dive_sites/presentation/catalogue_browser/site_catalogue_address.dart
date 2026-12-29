import 'package:equatable/equatable.dart';

import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';

/// Where the site catalogue browser lives. Its query says what it shows:
/// `section` (sites, wrecks or lakes), `country` (an ISO code, or `other`),
/// `region` (a name, or `other`) and the search words `q`.
const String kSiteCatalogueBrowserPath = '/sites/catalogue';

/// What the site catalogue browser shows, as its address says it.
///
/// With no country it is a section's top level, with a country that
/// country, and with a region the records of that region. At the top level
/// [words] search every section; below it they narrow the one list.
class SiteCatalogueAddress extends Equatable {
  const SiteCatalogueAddress({
    this.section = CatalogueSection.sites,
    this.country,
    this.region,
    this.words = '',
  });

  /// Reads a browser location. Anything it cannot make sense of falls back
  /// to the level above: an unknown section is the dive sites, and a region
  /// with no country is no region.
  factory SiteCatalogueAddress.fromUri(Uri uri) {
    final query = uri.queryParameters;
    final country = _country(query['country']);
    return SiteCatalogueAddress(
      section:
          CatalogueSection.values.asNameMap()[query['section']] ??
          CatalogueSection.sites,
      country: country,
      region: country == null ? null : _text(query['region']),
      words: query['q'] ?? '',
    );
  }

  final CatalogueSection section;

  /// An ISO code in upper case, or [kCatalogueOther].
  final String? country;

  /// A region's name, or [kCatalogueOther]. Never set without [country].
  final String? region;

  /// The search words as typed.
  final String words;

  /// The location that opens the browser here. Defaults and blanks are
  /// left out, so the top level is the bare path.
  String get location {
    final query = {
      if (section != CatalogueSection.sites) 'section': section.name,
      'country': ?country,
      if (country != null) 'region': ?region,
      if (words.trim().isNotEmpty) 'q': words,
    };
    return Uri(
      path: kSiteCatalogueBrowserPath,
      queryParameters: query.isEmpty ? null : query,
    ).toString();
  }

  /// The level above this one, with no search: a region's country, a
  /// country's section. The top level is its own parent.
  SiteCatalogueAddress get parent => SiteCatalogueAddress(
    section: section,
    country: region == null ? null : country,
  );

  SiteCatalogueAddress copyWith({
    CatalogueSection? section,
    String? country,
    String? region,
    String? words,
    bool clearCountry = false,
    bool clearRegion = false,
  }) {
    final newCountry = clearCountry ? null : country ?? this.country;
    // A region belongs to its country: another country takes none with it.
    final keptRegion = newCountry == this.country ? this.region : null;
    return SiteCatalogueAddress(
      section: section ?? this.section,
      country: newCountry,
      region: clearRegion || newCountry == null ? null : region ?? keptRegion,
      words: words ?? this.words,
    );
  }

  @override
  List<Object?> get props => [section, country, region, words];
}

String? _country(String? value) {
  final text = _text(value);
  if (text == null) return null;
  return text.toLowerCase() == kCatalogueOther
      ? kCatalogueOther
      : text.toUpperCase();
}

String? _text(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}
