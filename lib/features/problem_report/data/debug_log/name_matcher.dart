import 'dart:typed_data';

import 'package:submersion/core/text/fuzzy_match.dart';

/// What a name from the logbook belongs to, as its placeholder says.
enum NameKind {
  person('diver'),
  site('site'),
  place('place'),
  trip('trip'),
  gear('gear'),
  center('dive center'),
  computer('computer'),
  course('course'),
  certification('certification'),
  plan('plan'),
  account('account'),
  device('device'),
  item('name');

  const NameKind(this.label);

  final String label;
}

/// Something the diver can name, or a serial or phone number.
typedef KnownName = ({NameKind kind, String text});

/// A name found in a text, with what to write in its place.
typedef NameMatch = ({int start, int end, String label});

/// Finds the logbook's names in log messages.
///
/// Case and accents do not matter, and the longest name wins. A name has to be
/// a whole word, except in scripts written without spaces between words.
///
/// Labels are numbered in the order the names turn up, so one matcher has to
/// see the whole log.
class NameMatcher {
  NameMatcher(Iterable<KnownName> names) {
    for (final (:kind, :text) in names) {
      final folded = _Folded(text);
      var start = 0;
      var end = folded.length;
      while (start < end && folded.kindAt(start) == _CharKind.other) {
        start++;
      }
      while (end > start && folded.kindAt(end - 1) == _CharKind.other) {
        end--;
      }
      if (!_isDistinct(folded, start, end)) continue;
      final name = folded.substring(start, end);
      if (_kinds.containsKey(name)) continue;
      _kinds[name] = kind;
      final lengths = _lengths[folded.pairAt(start)] ??= [];
      if (!lengths.contains(name.length)) lengths.add(name.length);
    }
    for (final lengths in _lengths.values) {
      lengths.sort((a, b) => b - a);
    }
  }

  final _kinds = <String, NameKind>{};

  /// The lengths of the names that start with a pair of characters, longest
  /// first. Thousands of sites called "Blue ..." have few lengths, so each
  /// place in the log costs a few lookups however many names there are.
  final _lengths = <int, List<int>>{};

  final _labels = <String, String>{};
  final _counts = <String, int>{};

  /// Whether a name says more than an everyday word or number. Masking "Al" or
  /// "12" wherever it appears would leave little of a log to read.
  static bool _isDistinct(_Folded text, int start, int end) {
    var isNumber = true;
    var isUnspaced = false;
    for (var i = start; i < end; i++) {
      final unit = text.unitAt(i);
      if (unit < 0x30 || unit > 0x39) isNumber = false;
      if (text.kindAt(i) == _CharKind.unspaced) isUnspaced = true;
    }
    final length = end - start;
    return isNumber ? length >= 5 : length >= (isUnspaced ? 2 : 3);
  }

  /// The names in [text], in order and without overlaps.
  Iterable<NameMatch> matches(String text) sync* {
    if (_kinds.isEmpty) return;
    final folded = _Folded(text);
    var at = 0;
    while (at < folded.length - 1) {
      final end = _endOfNameAt(folded, at);
      if (end == null) {
        at++;
        continue;
      }
      yield (
        start: folded.originOf(at),
        end: folded.originOf(end),
        label: _labelOf(folded.substring(at, end)),
      );
      at = end;
    }
  }

  /// [text] with its names replaced.
  String mask(String text) {
    final result = StringBuffer();
    var at = 0;
    for (final (:start, :end, :label) in matches(text)) {
      result
        ..write(text.substring(at, start))
        ..write(label);
      at = end;
    }
    result.write(text.substring(at));
    return result.toString();
  }

  int? _endOfNameAt(_Folded text, int at) {
    final lengths = _lengths[text.pairAt(at)];
    if (lengths == null || !text.isWordEdge(at)) return null;
    for (final length in lengths) {
      final end = at + length;
      if (end <= text.length &&
          text.isWordEdge(end) &&
          _kinds.containsKey(text.substring(at, end))) {
        return end;
      }
    }
    return null;
  }

  String _labelOf(String name) => _labels[name] ??= _newLabel(_kinds[name]!);

  String _newLabel(NameKind kind) {
    final number = _counts[kind.label] = (_counts[kind.label] ?? 0) + 1;
    return '[${kind.label} $number]';
  }
}

enum _CharKind {
  other,

  /// Part of a word that spaces or punctuation set apart.
  spaced,

  /// Part of a script that does not set words apart, or that attaches
  /// particles to them as Korean does.
  unspaced,
}

/// A text as names are compared, by [foldForSearch], that still knows where
/// each of its characters came from.
class _Folded {
  factory _Folded(String text) {
    final units = <int>[];
    final origins = <int>[];
    final kinds = <_CharKind>[];
    var at = 0;
    for (final rune in text.runes) {
      final (folded, kind) = _foldRune(rune);
      for (var i = 0; i < folded.length; i++) {
        units.add(folded.codeUnitAt(i));
        origins.add(at);
        kinds.add(kind);
      }
      at += rune > 0xFFFF ? 2 : 1;
    }
    origins.add(at);
    return _Folded._(
      String.fromCharCodes(units),
      Uint32List.fromList(origins),
      kinds,
    );
  }

  _Folded._(this._text, this._origins, this._kinds);

  final String _text;
  final Uint32List _origins;
  final List<_CharKind> _kinds;

  static final _cache = <int, (String, _CharKind)>{};
  static final _word = RegExp(r'[\p{L}\p{N}\p{M}]', unicode: true);

  static (String, _CharKind) _foldRune(int rune) =>
      _cache[rune] ??= _foldNewRune(rune);

  static (String, _CharKind) _foldNewRune(int rune) {
    final char = String.fromCharCode(rune);
    final kind = !_word.hasMatch(char)
        ? _CharKind.other
        : _isUnspaced(rune)
        ? _CharKind.unspaced
        : _CharKind.spaced;
    return (foldForSearch(char), kind);
  }

  static bool _isUnspaced(int rune) => switch (rune) {
    // Thai, Lao, Tibetan and Burmese.
    >= 0x0E00 && <= 0x109F => true,
    // Hangul letters, Khmer.
    >= 0x1100 && <= 0x11FF || >= 0x1780 && <= 0x17FF => true,
    // Kana, Chinese characters and Hangul.
    >= 0x3040 && <= 0x9FFF || >= 0xAC00 && <= 0xD7AF => true,
    >= 0xF900 && <= 0xFAFF || >= 0xFF66 && <= 0xFF9F => true,
    >= 0x20000 && <= 0x3FFFF => true,
    _ => false,
  };

  int get length => _text.length;
  int unitAt(int index) => _text.codeUnitAt(index);
  _CharKind kindAt(int index) => _kinds[index];
  String substring(int start, int end) => _text.substring(start, end);
  int pairAt(int index) => unitAt(index) << 16 | unitAt(index + 1);

  /// Where in the original text the character at [index] starts, so that an
  /// accent that was dropped counts with the letter before it.
  int originOf(int index) => _origins[index];

  bool isWordEdge(int index) =>
      index == 0 ||
      index == length ||
      _kinds[index - 1] != _CharKind.spaced ||
      _kinds[index] != _CharKind.spaced;
}
