import 'package:drift/drift.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/text/fuzzy_match.dart';
import 'package:submersion/features/dive_sites/data/catalogue/catalogue_enum_names.dart';
import 'package:submersion/features/dive_sites/data/catalogue/catalogue_query_parts.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/repositories/site_catalogue_browse.dart';

/// The catalogue browser's reads, from the local cache database the
/// importer fills.
///
/// The counts group in the statement and are folded here: a country's code
/// may be stored in either case, and a missing country or region as null
/// or as blank text. There are at most a few hundred groups.
class LocalSiteCatalogueBrowse implements SiteCatalogueBrowse {
  LocalSiteCatalogueBrowse({LocalCacheDatabase? database})
    : _database = database;

  final LocalCacheDatabase? _database;

  @override
  Future<int> count(CatalogueKind kind) =>
      readSiteCatalogue(_database, 0, (db) async {
        final t = db.siteCatalogueEntries;
        final rows = countAll();
        final row =
            await (db.selectOnly(t)
                  ..addColumns([rows])
                  ..where(t.kind.equals(kind.name)))
                .getSingle();
        return row.read(rows) ?? 0;
      });

  @override
  Future<List<CatalogueCountryCount>> countries(CatalogueKind kind) =>
      readSiteCatalogue(_database, const [], (db) async {
        final t = db.siteCatalogueEntries;
        final rows = countAll();
        final name = t.country.max();
        final groups =
            await (db.selectOnly(t)
                  ..addColumns([t.countryCode, name, rows])
                  ..where(t.kind.equals(kind.name))
                  ..groupBy([t.countryCode]))
                .get();

        final counts = <String, int>{};
        final names = <String, String>{};
        for (final group in groups) {
          final code =
              _text(group.read(t.countryCode))?.toUpperCase() ??
              kCatalogueOther;
          counts[code] = (counts[code] ?? 0) + (group.read(rows) ?? 0);
          final named = _text(group.read(name));
          if (named != null) names.putIfAbsent(code, () => named);
        }
        final codes = counts.keys.toList()..sort(_otherLast);
        return [
          for (final code in codes)
            CatalogueCountryCount(
              code: code,
              name: code == kCatalogueOther ? null : names[code],
              count: counts[code]!,
            ),
        ];
      });

  @override
  Future<List<CatalogueRegionCount>> regions(
    CatalogueKind kind,
    String country,
  ) => readSiteCatalogue(_database, const [], (db) async {
    final t = db.siteCatalogueEntries;
    final rows = countAll();
    final groups =
        await (db.selectOnly(t)
              ..addColumns([t.region, rows])
              ..where(t.kind.equals(kind.name) & _inCountry(t, country))
              ..groupBy([t.region]))
            .get();

    final counts = <String, int>{};
    var unnamed = 0;
    for (final group in groups) {
      final region = _text(group.read(t.region));
      final count = group.read(rows) ?? 0;
      if (region == null) {
        unnamed += count;
      } else {
        counts[region] = (counts[region] ?? 0) + count;
      }
    }
    final named = counts.keys.toList()
      ..sort((a, b) {
        final folded = normalize(a).compareTo(normalize(b));
        return folded != 0 ? folded : a.compareTo(b);
      });
    return [
      for (final region in named)
        CatalogueRegionCount(region: region, count: counts[region]!),
      if (unnamed > 0) CatalogueRegionCount(count: unnamed),
    ];
  });

  @override
  Future<List<CatalogueBrowseRecord>> records(
    CatalogueBrowseScope scope, {
    String words = '',
  }) => readSiteCatalogue(_database, const [], (db) async {
    final t = db.siteCatalogueEntries;
    final wanted = catalogueSearchWords(words);
    final region = scope.region;
    // Only what a row shows is read: a list can hold thousands of records,
    // and decoding a whole row's lists is the costly part of a read.
    final rows =
        await (db.selectOnly(t)
              ..addColumns([
                t.id,
                t.name,
                t.locality,
                t.bodyOfWater,
                t.maxDepth,
                t.kind,
              ])
              ..where(
                [
                  t.kind.equals(scope.kind.name),
                  _inCountry(t, scope.country),
                  if (region != null) _inRegion(t, region),
                  if (wanted.isNotEmpty)
                    // A list that spans regions can be narrowed to one.
                    catalogueListHasEveryWord(
                      t,
                      wanted,
                      withRegion: region == null,
                    ),
                ].reduce((a, b) => a & b),
              )
              ..orderBy([for (final term in catalogueByName) term(t)]))
            .get();
    return [
      for (final row in rows)
        CatalogueBrowseRecord(
          id: row.read(t.id)!,
          name: row.read(t.name)!,
          place: catalogueBrowsePlace(
            locality: row.read(t.locality),
            bodyOfWater: row.read(t.bodyOfWater),
          ),
          maxDepth: row.read(t.maxDepth),
          kind: catalogueKindsByName[row.read(t.kind)] ?? CatalogueKind.site,
        ),
    ];
  });
}

/// Rows of [country]: an ISO code in either case, or [kCatalogueOther] for
/// the rows that name none.
Expression<bool> _inCountry($SiteCatalogueEntriesTable t, String country) =>
    country == kCatalogueOther
    ? _blank(t.countryCode)
    : t.countryCode.trim().unicodeLower().equals(country.toLowerCase());

/// Rows of [region], or of none for [kCatalogueOther].
Expression<bool> _inRegion($SiteCatalogueEntriesTable t, String region) =>
    region == kCatalogueOther
    ? _blank(t.region)
    : t.region.trim().equals(region);

Expression<bool> _blank(Expression<String> column) =>
    column.isNull() | column.trim().equals('');

/// Codes in order, [kCatalogueOther] after them all.
int _otherLast(String a, String b) {
  if (a == kCatalogueOther) return b == kCatalogueOther ? 0 : 1;
  if (b == kCatalogueOther) return -1;
  return a.compareTo(b);
}

String? _text(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}
