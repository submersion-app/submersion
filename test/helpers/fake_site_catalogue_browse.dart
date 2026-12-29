import 'package:submersion/core/text/fuzzy_match.dart';
import 'package:submersion/features/dive_sites/data/catalogue/site_catalogue_parser.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/repositories/site_catalogue_browse.dart';

/// An in-memory [SiteCatalogueBrowse] with the real one's rules, for tests
/// that are not about the local cache database.
///
/// [sites] may be changed between calls, which is how a test shows a
/// catalogue that finishes loading.
class FakeSiteCatalogueBrowse implements SiteCatalogueBrowse {
  FakeSiteCatalogueBrowse([List<CatalogueSite> sites = const []])
    : sites = List.of(sites);

  List<CatalogueSite> sites;

  /// The scope of every [records] call, in order.
  final List<CatalogueBrowseScope> scopesAsked = [];

  @override
  Future<int> count(CatalogueKind kind) async =>
      sites.where((site) => site.kind == kind).length;

  @override
  Future<List<CatalogueCountryCount>> countries(CatalogueKind kind) async {
    final counts = <String, int>{};
    final names = <String, String>{};
    for (final site in sites.where((site) => site.kind == kind)) {
      final code = _country(site);
      counts[code] = (counts[code] ?? 0) + 1;
      if (_text(site.country) case final name?) {
        names.putIfAbsent(code, () => name);
      }
    }
    final codes = counts.keys.toList()
      ..sort((a, b) {
        if (a == kCatalogueOther) return b == kCatalogueOther ? 0 : 1;
        if (b == kCatalogueOther) return -1;
        return a.compareTo(b);
      });
    return [
      for (final code in codes)
        CatalogueCountryCount(
          code: code,
          name: code == kCatalogueOther ? null : names[code],
          count: counts[code]!,
        ),
    ];
  }

  @override
  Future<List<CatalogueRegionCount>> regions(
    CatalogueKind kind,
    String country,
  ) async {
    final counts = <String, int>{};
    var unnamed = 0;
    final wanted = country == kCatalogueOther
        ? kCatalogueOther
        : country.toUpperCase();
    for (final site in sites) {
      if (site.kind != kind || _country(site) != wanted) continue;
      final region = _text(site.region);
      if (region == null) {
        unnamed++;
      } else {
        counts[region] = (counts[region] ?? 0) + 1;
      }
    }
    final named = counts.keys.toList()
      ..sort((a, b) => normalize(a).compareTo(normalize(b)));
    return [
      for (final region in named)
        CatalogueRegionCount(region: region, count: counts[region]!),
      if (unnamed > 0) CatalogueRegionCount(count: unnamed),
    ];
  }

  @override
  Future<List<CatalogueBrowseRecord>> records(
    CatalogueBrowseScope scope, {
    String words = '',
  }) async {
    scopesAsked.add(scope);
    final wanted = normalize(
      words,
    ).split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();
    final country = scope.country == kCatalogueOther
        ? kCatalogueOther
        : scope.country.toUpperCase();
    final region = scope.region;
    final found = [
      for (final site in sites)
        if (site.kind == scope.kind && _country(site) == country)
          if (region == null ||
              (region == kCatalogueOther
                  ? _text(site.region) == null
                  : _text(site.region) == region))
            if (wanted.every(
              (word) => _listText(
                site,
                withRegion: region == null,
              ).any((text) => normalize(text).contains(word)),
            ))
              site,
    ]..sort(_byName);
    return [
      for (final site in found)
        CatalogueBrowseRecord(
          id: site.id,
          name: site.name,
          place: catalogueBrowsePlace(
            locality: site.locality,
            bodyOfWater: site.bodyOfWater,
          ),
          maxDepth: site.maxDepth,
          kind: site.kind,
        ),
    ];
  }
}

/// What a browse list matches words against: the name, and the place one
/// row can differ from the next by. Never the country, and the region only
/// in a list that spans regions.
List<String> _listText(CatalogueSite site, {required bool withRegion}) => [
  site.name,
  ?site.locality,
  ?site.island,
  ?site.bodyOfWater,
  if (withRegion) ?site.region,
];

String _country(CatalogueSite site) =>
    _text(site.countryCode)?.toUpperCase() ?? kCatalogueOther;

String? _text(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

int _byName(CatalogueSite a, CatalogueSite b) {
  final byText = catalogueSearchText(a).compareTo(catalogueSearchText(b));
  if (byText != 0) return byText;
  final byName = a.name.compareTo(b.name);
  return byName != 0 ? byName : a.id.compareTo(b.id);
}
