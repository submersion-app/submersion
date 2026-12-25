import 'dart:math';

import 'package:submersion/core/text/edit_distance.dart';
import 'package:submersion/core/text/fuzzy_match.dart';

const _maxSuggestions = 5;

/// The score a name needs to be offered at all.
const _minScore = 0.5;

/// Up to five candidates for a mistyped name, best first; ties keep the order
/// of [candidates].
///
/// Scored by the better of two measures: Dice similarity over bigrams (the
/// site resolver's measure, good for a shared stem) and a normalized
/// Damerau-Levenshtein distance (good for a transposition like `nmae`,
/// which shares no bigram with `name`). A prefix match always ranks, so a
/// partial word while typing still suggests.
List<String> suggestNames(String typed, Iterable<String> candidates) =>
    NameSuggester(candidates).suggest(typed);

/// [suggestNames] over a list held ready to be asked again: the editor asks
/// on every edit of an unresolved name, on the UI isolate (#3849), so what a
/// candidate needs for scoring is worked out once, here, rather than on each
/// comparison.
class NameSuggester {
  NameSuggester(Iterable<String> candidates)
    : _candidates = [for (final c in candidates) _Candidate(c)];

  final List<_Candidate> _candidates;

  late final _rowWidth =
      _candidates.fold(0, (longest, c) => max(longest, c.lower.length)) + 1;

  List<String> suggest(String typed) {
    final t = typed.toLowerCase();
    final typedDice = DiceText(t);
    final rows = EditDistanceRows(_rowWidth);
    final best = <(_Candidate, double)>[];
    for (final c in _candidates) {
      final full = best.length == _maxSuggestions;
      final bar = full ? best.last.$2 : _minScore;
      // Nothing scores above 1, and a tie stays behind what came first.
      if (full && bar == 1.0) break;
      final score = _score(t, typedDice, c, bar, rows);
      if (full ? score <= bar : score < bar) continue;
      if (full) best.removeLast();
      var at = best.length;
      while (at > 0 && best[at - 1].$2 < score) {
        at--;
      }
      best.insert(at, (c, score));
    }
    return [for (final b in best) b.$1.label];
  }

  /// The score of [c], exact whenever it reaches [bar]. Below that the name
  /// is not offered, so the distance gives up as soon as it cannot help.
  double _score(
    String t,
    DiceText typedDice,
    _Candidate c,
    double bar,
    EditDistanceRows rows,
  ) {
    final lower = c.lower;
    if (lower.startsWith(t) && t.isNotEmpty) return 1.0;
    final dice = typedDice.similarity(c.dice);
    final maxLen = max(t.length, lower.length);
    if (maxLen == 0) return dice;
    final limit = ((1 - max(dice, bar)) * maxLen).ceil();
    return max(dice, 1 - editDistanceWithin(limit, t, lower, rows) / maxLen);
  }
}

class _Candidate {
  _Candidate(String label) : this._(label, label.toLowerCase());

  _Candidate._(this.label, this.lower) : dice = DiceText(lower);

  final String label;
  final String lower;
  final DiceText dice;
}
