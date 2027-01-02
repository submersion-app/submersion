/// A stretch of text. No rule touches a closed one any more.
typedef TextPiece = ({String text, bool isClosed});

/// What to write in place of a part of a text.
typedef Replacement = ({int start, int end, String label});

/// A text being masked by one rule after the other.
///
/// What a rule has written or decided to keep is closed to the rules after
/// it. Otherwise a diver called "Path" would turn `[path]` into nonsense.
class MaskedText {
  MaskedText(Iterable<TextPiece> pieces) : _pieces = List.unmodifiable(pieces);

  List<TextPiece> _pieces;

  /// Replaces what [pattern] finds in the open parts. [replace] returns null
  /// to leave a match open to later rules, or the match itself to protect it
  /// from them. A part without any of the [hints] is not searched.
  void replaceAll(
    RegExp pattern,
    String? Function(Match match) replace, {
    List<String> hints = const [''],
  }) => replaceFound(
    (text) => hints.any(text.contains)
        ? [
            for (final match in pattern.allMatches(text))
              if (replace(match) case final label?)
                (start: match.start, end: match.end, label: label),
          ]
        : const [],
  );

  /// Replaces the parts of each open piece that [find] returns, which have to
  /// be in order and must not overlap.
  void replaceFound(Iterable<Replacement> Function(String text) find) =>
      _pieces = List.unmodifiable([
        for (final piece in _pieces)
          if (piece.isClosed)
            piece
          else
            ..._replaceIn(piece.text, find(piece.text)),
      ]);

  static Iterable<TextPiece> _replaceIn(
    String text,
    Iterable<Replacement> replacements,
  ) sync* {
    var at = 0;
    for (final (:start, :end, :label) in replacements) {
      if (start > at) yield (text: text.substring(at, start), isClosed: false);
      yield (text: label, isClosed: true);
      at = end;
    }
    if (at < text.length) yield (text: text.substring(at), isClosed: false);
  }

  @override
  String toString() => [for (final piece in _pieces) piece.text].join();
}
