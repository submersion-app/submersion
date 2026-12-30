/// The note lines the Diving Log import writes for values no field holds,
/// and which of them say nothing worth keeping (issue #6332).
///
/// Shared by the import, which leaves such a line out, and by the clean-up
/// of dives imported before it did, so both follow the same rules.
abstract final class DivingLogNoteLines {
  static const suitPrefix = 'Suit: ';
  static const altitudePrefix = 'Altitude / surface pressure: ';
  static const gasPrefix = 'Gas / computer settings: ';

  /// Gas names with no mix, lowercase, in the languages Dive Log ships in
  /// (English, Czech, Danish, Dutch, French, German, Italian, Japanese,
  /// Spanish, Swedish). A name with a mix, such as "Nitrox 32", is not here:
  /// a cylinder without a recorded mix would lose it.
  static const _plainGasNames = {
    'air',
    'luft',
    'pressluft',
    'druckluft',
    'aria',
    'aire',
    'lucht',
    'perslucht',
    'vzduch',
    '空気',
    'nitrox',
    'ean',
    'eanx',
    'enriched air',
    'ナイトロックス',
    'trimix',
    'トライミックス',
    'heliox',
  };

  /// A height range from zero up, such as "0m ... 850m".
  static final _lowestAltitudeRange = RegExp(
    r'^0\s*(?:m|ft)?\s*(?:\.{2,3}|…|-|–)\s*[1-9]\d*(?:[.,]\d+)?\s*(?:m|ft)?$',
    caseSensitive: false,
  );

  /// Whether [gas] is only a gas name, which the cylinder's mix covers.
  static bool isPlainGasName(String gas) =>
      _plainGasNames.contains(gas.trim().toLowerCase());

  /// Whether [altitude] is the lowest altitude range, the one every dive
  /// near sea level gets.
  static bool isLowestAltitudeRange(String altitude) =>
      _lowestAltitudeRange.hasMatch(altitude.trim());

  /// [notes] without the generated lines that say nothing; the very same
  /// text when there are none. [suitLinked] is whether a wetsuit or drysuit
  /// is on the dive, which is what makes its suit line redundant.
  ///
  /// Only whole lines in the generated format go, each with the blank line
  /// that set it apart. The import writes the suit as a paragraph of its
  /// own after the diver's comment, so a suit line inside other text is the
  /// diver's and stays, and of several only the last can be the import's.
  static String clean(String notes, {required bool suitLinked}) {
    final lines = notes.split('\n');
    bool blankAt(int i) =>
        i < 0 || i >= lines.length || lines[i].trim().isEmpty;
    final suitLine = suitLinked
        ? lines.lastIndexWhere((l) => _value(l, suitPrefix) != null)
        : -1;
    final needless = {
      for (var i = 0; i < lines.length; i++)
        if (_isNeedless(lines[i]) ||
            (i == suitLine && blankAt(i - 1) && blankAt(i + 1)))
          i,
    };
    if (needless.isEmpty) return notes;

    final kept = <String>[];
    var i = 0;
    while (i < lines.length) {
      if (!needless.contains(i)) {
        kept.add(lines[i++]);
        continue;
      }
      while (needless.contains(i)) {
        i++;
      }
      // A whole paragraph went, so one of its two blank lines goes too.
      final paragraphEnds = blankAt(i);
      if (!paragraphEnds) continue;
      if (kept.isEmpty) {
        if (i < lines.length) i++;
      } else if (kept.last.trim().isEmpty) {
        kept.removeLast();
      }
    }
    return kept.join('\n');
  }

  static bool _isNeedless(String line) {
    if (_value(line, gasPrefix) case final gas?) return isPlainGasName(gas);
    if (_value(line, altitudePrefix) case final altitude?) {
      return isLowestAltitudeRange(altitude);
    }
    return false;
  }

  /// What follows [prefix] on [line], or null when the line is not one.
  static String? _value(String line, String prefix) {
    if (!line.startsWith(prefix)) return null;
    final value = line.substring(prefix.length).trim();
    return value.isEmpty ? null : value;
  }
}
