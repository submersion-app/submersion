import 'package:path/path.dart' as p;

import 'package:submersion/core/text/fuzzy_match.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';

/// Picture files sorted out by the species their names hold (issue #5694).
class SpeciesFileMatches {
  const SpeciesFileMatches({
    required this.filesBySpecies,
    required this.unmatched,
  });

  /// Species id to its files, sorted by file name.
  final Map<String, List<String>> filesBySpecies;

  /// The files whose names hold no species' scientific name, sorted the same
  /// way.
  final List<String> unmatched;
}

typedef _Name = ({List<String> words, String speciesId});

/// A run of letters, Latin or not: digits and punctuation separate words, so
/// a number stuck to a name (`vulgaris2`) is not part of it, and so does a
/// change of script, as Chinese and Japanese put no space beside a name.
final _word = RegExp(
  r'\p{Script=Latin}+|[^\P{L}\p{Script=Latin}]+',
  unicode: true,
);

/// The words of [text] in lower case and without accents, which a Mac stores
/// apart from their letters in a file name.
List<String> _wordsOf(String text) => [
  for (final match in _word.allMatches(foldForSearch(text))) match[0]!,
];

/// Matches each of [paths] to the species whose full scientific name its
/// file name holds as whole words in a row, ignoring case, accents and what
/// stands between them. The folder's name counts for nothing.
///
/// The name with most words wins, so a subspecies is preferred to its
/// species; between equals, the one named first. Groups have no scientific
/// name. Two species of one name give way to the built-in one, then to the
/// first in [species].
SpeciesFileMatches matchFilesToSpecies(
  Iterable<String> paths,
  Iterable<Species> species,
) {
  final namesByFirstWord = _indexNames(species);
  final filesBySpecies = <String, List<String>>{};
  final unmatched = <String>[];
  for (final path in paths.toList()..sort(_byFileName)) {
    final id = _speciesNamedIn(
      _wordsOf(p.basenameWithoutExtension(path)),
      namesByFirstWord,
    );
    if (id == null) {
      unmatched.add(path);
    } else {
      filesBySpecies.putIfAbsent(id, () => []).add(path);
    }
  }
  return SpeciesFileMatches(
    filesBySpecies: filesBySpecies,
    unmatched: unmatched,
  );
}

int _byFileName(String a, String b) {
  final byName = compareTextForSort(p.basename(a), p.basename(b));
  return byName != 0 ? byName : a.compareTo(b);
}

/// Every name under its first word, so a file is compared with the few names
/// that could start at each of its words rather than with the whole catalogue.
Map<String, List<_Name>> _indexNames(Iterable<Species> species) {
  final taken = <String>{};
  final index = <String, List<_Name>>{};
  for (final builtIn in [true, false]) {
    for (final s in species) {
      if (s.isBuiltIn != builtIn || s.isGroup) continue;
      final words = _wordsOf(s.scientificName ?? '');
      if (words.isEmpty || !taken.add(words.join(' '))) continue;
      index.putIfAbsent(words.first, () => []).add((
        words: words,
        speciesId: s.id,
      ));
    }
  }
  return index;
}

String? _speciesNamedIn(List<String> words, Map<String, List<_Name>> names) {
  _Name? best;
  for (var at = 0; at < words.length; at++) {
    for (final name in names[words[at]] ?? const <_Name>[]) {
      final longer = name.words.length > (best?.words.length ?? 0);
      if (longer && _standsAt(name.words, words, at)) best = name;
    }
  }
  return best?.speciesId;
}

bool _standsAt(List<String> name, List<String> words, int at) {
  if (at + name.length > words.length) return false;
  for (var i = 0; i < name.length; i++) {
    if (words[at + i] != name[i]) return false;
  }
  return true;
}
