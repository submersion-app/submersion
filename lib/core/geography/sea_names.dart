import 'package:submersion/core/services/geocoding/sea_area.dart';
import 'package:submersion/core/text/fuzzy_match.dart';

/// Seas the IHO table names on their own that a diver counts as part of a
/// larger one (issue #4990), keyed by the larger sea's English name.
///
/// The table names a point by the smallest area holding it, so a site off
/// Dubrovnik carries "Adriatic Sea" and one in Dahab "Gulf of Aqaba": a
/// search for the Mediterranean or the Red Sea would leave them out. Each
/// sea listed here is one IHO Special Publication 23 places inside the
/// larger sea. `sea_area_asset_test.dart` holds every name to the shipped
/// table.
const Map<String, List<String>> marginalSeas = {
  'Mediterranean Sea': [
    'Adriatic Sea',
    'Aegean Sea',
    'Alboran Sea',
    'Balearic Sea',
    'Ionian Sea',
    'Ligurian Sea',
    'Tyrrhenian Sea',
  ],
  'Red Sea': ['Gulf of Aqaba', 'Gulf of Suez'],
  'Baltic Sea': ['Gulf of Bothnia', 'Gulf of Finland', 'Gulf of Riga'],
};

/// Folded query length below which only a whole sea name matches: two
/// letters start the names of too many seas.
const int _minPrefixLength = 3;

/// How many seas a word must name a part of before it reads as a word for
/// "sea" ("sea", "mer", "Meer", "golfe") rather than the name of one.
const int _genericWordSeas = 3;

/// Apostrophes and hyphens part words in sea names ("golfe d'Aqaba",
/// "Adriai-tenger"), so the name after one can be typed on its own.
final RegExp _wordBreak = RegExp(r"['’\-‐‑]");
final RegExp _whitespace = RegExp(r'\s+');

/// The English names of the seas a search [query] names (issue #4990), in
/// any language of [areas], with the seas inside each ([marginalSeas]).
///
/// The built-in catalogue names each site's sea in English. A diver types
/// the name their own language gives it ("Méditerranée"), often without the
/// word for sea, and expects a sea to bring in the seas within it. A name
/// matches when it is the whole query, or, from three folded characters on,
/// when the query starts the name or one of its words ("Adriatique" finds
/// "mer Adriatique", "Medit" the Mediterranean). A query made only of words
/// for "sea" names nothing: "mer" alone would otherwise list every sea.
/// Empty when the query names no sea.
Set<String> seaNamesMatching(String query, Iterable<SeaArea> areas) {
  final key = _fold(query);
  if (key.isEmpty) return const {};

  final _SeaNameTable(:namesBySea, :generic) = _tableOf(areas);
  final namesASea = key.split(' ').any((word) => !generic.contains(word));

  final found = <String>{};
  for (final MapEntry(key: sea, value: names) in namesBySea.entries) {
    final matches = names.any(
      (name) =>
          name == key ||
          (namesASea &&
              key.length >= _minPrefixLength &&
              (name.startsWith(key) || name.contains(' $key'))),
    );
    if (matches) found.add(sea);
  }
  return {
    for (final sea in found) ...[sea, ...?marginalSeas[sea]],
  };
}

/// Whether a stored body-of-water [text] is the name, in any language of
/// [areas], of one of [seas] (English names, as [seaNamesMatching] gives
/// them). A diver's own site keeps its sea in the language it was named in
/// ("mer Adriatique"), so a search finds it by matching the whole name.
bool seaTextNames(String text, Set<String> seas, Iterable<SeaArea> areas) {
  final folded = _fold(text);
  if (folded.isEmpty) return false;
  final namesBySea = _tableOf(areas).namesBySea;
  return seas.any((sea) => namesBySea[sea]?.contains(folded) ?? false);
}

_SeaNameTable _tableOf(Iterable<SeaArea> areas) =>
    _tables[areas] ??= _SeaNameTable.of(areas);

/// Each sea's folded names and the words for "sea", worked out once per
/// table: the site picker searches as the diver types.
final Expando<_SeaNameTable> _tables = Expando('seaNameTables');

class _SeaNameTable {
  const _SeaNameTable(this.namesBySea, this.generic);

  factory _SeaNameTable.of(Iterable<SeaArea> areas) {
    final namesBySea = <String, Set<String>>{};
    for (final area in areas) {
      (namesBySea[area.name] ??= {}).addAll([
        _fold(area.name),
        for (final name in area.localizedNames.values) _fold(name),
      ]);
    }
    return _SeaNameTable(namesBySea, _genericWords(namesBySea));
  }

  /// Every folded name of each sea, keyed by its English name.
  final Map<String, Set<String>> namesBySea;

  /// The words for "sea" ([_genericWordSeas]).
  final Set<String> generic;
}

/// [text] folded as the catalogue folds its search text, with word breaks
/// read as spaces and runs of whitespace collapsed.
String _fold(String text) => normalize(text)
    .replaceAll(_wordBreak, ' ')
    .split(_whitespace)
    .where((w) => w.isNotEmpty)
    .join(' ');

/// The words that turn up in the names of at least [_genericWordSeas] seas.
Set<String> _genericWords(Map<String, Set<String>> namesBySea) {
  final seasByWord = <String, Set<String>>{};
  for (final MapEntry(key: sea, value: names) in namesBySea.entries) {
    for (final name in names) {
      for (final word in name.split(' ')) {
        (seasByWord[word] ??= {}).add(sea);
      }
    }
  }
  return {
    for (final MapEntry(key: word, value: seas) in seasByWord.entries)
      if (seas.length >= _genericWordSeas) word,
  };
}
