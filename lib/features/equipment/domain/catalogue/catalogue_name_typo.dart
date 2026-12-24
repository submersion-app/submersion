import 'dart:math';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/text/edit_distance.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';

// Which spellings of a gear name count as a typo of another (issue #5770).
//
// Word by word, and strict: the catalogue holds hundreds of pairs of
// different models a letter or two apart ("AL1200NP" and "AL1200WP", "Mark
// II" and "Mark III"). Only a longer word may hold a typo; a number, a short
// code or a Roman numeral is the same or it is another model.

final RegExp _wordRuns = RegExp(r'\p{N}+|\p{L}+', unicode: true);
final RegExp _digits = RegExp(r'\p{N}', unicode: true);
final RegExp _roman = RegExp(r'^[ivx]+$');

/// The shortest word a typo is looked for in.
const int _shortestTypoWord = 4;

/// The words of a gear name as the typo rule compares them: runs of letters
/// and runs of digits, case folded, so "Perdix2" and "Perdix 2" agree. A
/// plus sign is the word "plus", as in [catalogueNameKey].
List<String> catalogueTypoWords(String value) => [
  for (final run in _wordRuns.allMatches(
    value.toLowerCase().replaceAll('+', ' plus '),
  ))
    run[0]!,
];

/// How many edits a word of [length] letters may hold.
int _allowedEdits(int length) => switch (length) {
  < _shortestTypoWord => 0,
  < 8 => 1,
  _ => 2,
};

bool _mayHoldTypo(String word) =>
    word.length >= _shortestTypoWord &&
    !_digits.hasMatch(word) &&
    !_roman.hasMatch(word);

/// The edits between [a] and [b], or null past what the shorter allows.
int? _editsWithinLimit(String a, String b) {
  final limit = _allowedEdits(min(a.length, b.length));
  if (limit == 0) return a == b ? 0 : null;
  final edits = editDistanceWithin(limit, a, b);
  return edits <= limit ? edits : null;
}

int? _wordEdits(String a, String b) {
  if (a == b) return 0;
  return _mayHoldTypo(a) && _mayHoldTypo(b) ? _editsWithinLimit(a, b) : null;
}

int? _least(Iterable<int?> edits) {
  int? least;
  for (final value in edits) {
    if (value != null && (least == null || value < least)) least = value;
  }
  return least;
}

/// How many edits turn the model name [typed] into the nearest of [names]
/// (a record's model and aliases); 0 for the same name, null when it is a
/// typo of none. The names must have as many words, each the same or close,
/// in order.
int? catalogueModelTypoEdits(String typed, Iterable<String> names) {
  final key = catalogueNameKey(typed);
  if (key.isEmpty) return null;
  final words = catalogueTypoWords(typed);
  int? editsTo(String name) {
    if (catalogueNameKey(name) == key) return 0;
    final others = catalogueTypoWords(name);
    if (others.length != words.length) return null;
    var total = 0;
    for (var i = 0; i < words.length; i++) {
      final edits = _wordEdits(words[i], others[i]);
      if (edits == null) return null;
      total += edits;
    }
    return total;
  }

  return _least(names.map(editsTo));
}

/// The digits of a maker's key, which a typo must leave alone.
String _digitsOf(String key) =>
    _digits.allMatches(key).map((digit) => digit[0]).join();

/// The one maker with a record of [type] that [brand] is a typo of, by its
/// name or an alias, in the maker's own spelling. A maker is compared as one
/// word, so "Aqualng" finds Aqua Lung.
///
/// Null when [brand] names a maker of any type already (that is no typo),
/// is close to none, or is as close to two.
String? catalogueClosestMaker(
  EquipmentCatalogue catalogue,
  EquipmentType type,
  String? brand,
) {
  final key = catalogueNameKey(brand ?? '');
  if (key.isEmpty || catalogue.namesMaker(key)) return null;
  final digits = _digitsOf(key);
  String? closest;
  int? fewest;
  var tied = false;
  for (final MapEntry(key: name, value: keys)
      in catalogue.manufacturerKeys(type).entries) {
    final edits = _least([
      for (final other in keys)
        if (_digitsOf(other) == digits) _editsWithinLimit(key, other),
    ]);
    if (edits == null || (fewest != null && edits > fewest)) continue;
    tied = edits == fewest;
    (closest, fewest) = (name, edits);
  }
  return tied ? null : closest;
}

/// How many edits [typed], which the diver may still be typing, is from a
/// record's [names] (makers, models or both); null when one of its words
/// matches none of theirs, or it has no words.
///
/// Every word is matched on its own, in any order. A longer word may also be
/// part of a name, and the last one the start of a word, itself with a typo
/// ("Shearwt"). Numbers and Roman numerals must be whole: "mk2" is not the
/// MK25.
int? catalogueTypedEdits(String typed, Iterable<String> names) {
  final words = catalogueTypoWords(typed);
  if (words.isEmpty) return null;
  final keys = names.map(catalogueNameKey).toList();
  final others = {...names.expand(catalogueTypoWords), ...keys};
  var total = 0;
  for (final (index, word) in words.indexed) {
    final edits = _typedWordEdits(
      word,
      others,
      keys,
      isLast: index == words.length - 1,
    );
    if (edits == null) return null;
    total += edits;
  }
  return total;
}

int? _typedWordEdits(
  String word,
  Set<String> others,
  List<String> keys, {
  required bool isLast,
}) {
  if (others.contains(word)) return 0;
  final exactOnly = _digits.hasMatch(word) || _roman.hasMatch(word);
  if (exactOnly) return null;
  if (isLast && others.any((other) => other.startsWith(word))) return 0;
  if (!_mayHoldTypo(word)) return null;
  if (keys.any((key) => key.contains(word))) return 0;
  return _least([
    for (final other in others) ...[
      _wordEdits(word, other),
      if (isLast && _mayHoldTypo(other)) _startEdits(word, other),
    ],
  ]);
}

/// The edits between [word] and the nearest start of the longer [other].
int? _startEdits(String word, String other) {
  final reach = _allowedEdits(word.length);
  return _least([
    for (
      var end = word.length - reach;
      end <= word.length + reach && end < other.length;
      end++
    )
      _editsWithinLimit(word, other.substring(0, end)),
  ]);
}
