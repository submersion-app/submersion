import 'package:drift/drift.dart';

import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/local_cache_database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/text/fuzzy_match.dart';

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
