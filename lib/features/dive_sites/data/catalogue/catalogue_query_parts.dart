import 'package:drift/drift.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/local_cache_database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/text/fuzzy_match.dart';
import 'package:submersion/features/dive_sites/data/catalogue/site_catalogue_parser.dart';

const _log = LoggerService('SiteCatalogueRead');

/// The escape character for LIKE patterns built from typed text.
const kCatalogueLikeEscape = r'\';

/// Runs [body] against the local cache ([database], or the app's own),
/// answering [fallback] when the database is not open (most widget tests,
/// a failed startup step) or the query fails.
///
/// Built-in sites are a convenience, and no screen should break for want
/// of them: every read of the catalogue goes through here.
Future<T> readSiteCatalogue<T>(
  LocalCacheDatabase? database,
  T fallback,
  Future<T> Function(LocalCacheDatabase db) body,
) async {
  final LocalCacheDatabase db;
  try {
    db = database ?? LocalCacheDatabaseService.instance.database;
  } on StateError {
    return fallback;
  }
  try {
    return await body(db);
  } catch (error, stackTrace) {
    _log.warning(
      'A site catalogue read failed; answering as an empty catalogue',
      error: error,
      stackTrace: stackTrace,
    );
    return fallback;
  }
}

/// The words of typed text as a search matches them: folded the way the
/// catalogue's search text is, and split exactly as SiteQuery splits a
/// picker query.
List<String> catalogueSearchWords(String text) => normalize(
  text,
).split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();

/// Rows whose search text holds every one of [words], which must not be
/// empty.
Expression<bool> catalogueHasEveryWord(
  $SiteCatalogueEntriesTable t,
  List<String> words,
) => words
    .map<Expression<bool>>(
      (word) => t.searchText.like(
        '%${escapeCatalogueLike(word)}%',
        escapeChar: kCatalogueLikeEscape,
      ),
    )
    .reduce((a, b) => a & b);

/// Where [needle] starts in [text], from 1, or 0 when it is not there.
/// Taken as written: no character of the needle is a wildcard.
Expression<int> _at(Expression<String> text, String needle) =>
    FunctionCallExpression<int>('instr', [text, Variable.withString(needle)]);

/// Rows with [word] in the site's own name. The search text is the folded
/// name, then [kCatalogueNameEnd], then the place: a word never contains
/// that mark, so it is in the name exactly when it first appears before it.
Expression<bool> catalogueNameHasWord(
  $SiteCatalogueEntriesTable t,
  String word,
) {
  final at = _at(t.searchText, word);
  return at.isBiggerThanValue(0) &
      at.isSmallerThan(_at(t.searchText, kCatalogueNameEnd));
}

/// Rows a browse list keeps for [words], which must not be empty: each
/// word is in the record's name, or in the place one row of the list can
/// differ from the next by. That is the locality, the island and the body
/// of water, and with [withRegion] the region.
///
/// Never the country, nor the region of a list that is for one region:
/// every row of the list has them, and the search text holds them, so a
/// word found there ("king" in the United Kingdom, "new" in New Jersey)
/// would keep the whole list.
Expression<bool> catalogueListHasEveryWord(
  $SiteCatalogueEntriesTable t,
  List<String> words, {
  required bool withRegion,
}) {
  Expression<bool> inPlace(Expression<String> column, String word) =>
      _at(column.searchFold(), word).isBiggerThanValue(0);
  return words
      .map<Expression<bool>>(
        (word) => [
          catalogueNameHasWord(t, word),
          inPlace(t.locality, word),
          inPlace(t.island, word),
          inPlace(t.bodyOfWater, word),
          if (withRegion) inPlace(t.region, word),
        ].reduce((a, b) => a | b),
      )
      .reduce((a, b) => a & b);
}

/// [word] with LIKE's wildcards made literal, so a search for "100%" finds
/// that text and not everything.
String escapeCatalogueLike(String word) => word
    .replaceAll(
      kCatalogueLikeEscape,
      '$kCatalogueLikeEscape$kCatalogueLikeEscape',
    )
    .replaceAll('%', '$kCatalogueLikeEscape%')
    .replaceAll('_', '${kCatalogueLikeEscape}_');

/// By name as a reader expects it: the search text begins with the folded
/// name, so "little shark" and "Épave" sort among the L and E names. SQLite
/// compares the raw name byte by byte, which would put both after "Zenobia".
/// The raw name and the id only settle ties.
final List<OrderingTerm Function($SiteCatalogueEntriesTable)> catalogueByName =
    [
      (t) => OrderingTerm.asc(t.searchText),
      (t) => OrderingTerm.asc(t.name),
      (t) => OrderingTerm.asc(t.id),
    ];
