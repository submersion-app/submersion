import 'package:submersion/core/text/markdown/notes_markdown.dart';

/// The gases other than air that a dive's cylinders have: an enriched one
/// without helium, and one with helium.
typedef RecordedGases = ({bool nitrox, bool helium});

/// The note lines the Diving Log import writes for values no field holds,
/// and which of them say nothing worth keeping (issue #6332).
///
/// Shared by the import, which leaves such a line out, and by the clean-up
/// of dives imported before it did, so both follow the same rules.
abstract final class DivingLogNoteLines {
  static const suitPrefix = 'Suit: ';
  static const altitudePrefix = 'Altitude / surface pressure: ';
  static const gasPrefix = 'Gas / computer settings: ';

  /// Names of air, lowercase, in the languages Dive Log ships in (English,
  /// Czech, Danish, Dutch, French, German, Italian, Japanese, Spanish,
  /// Swedish).
  static const _airNames = {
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
  };

  /// Names of nitrox, without a mix. A name with one, such as "Nitrox 32",
  /// is not here: it says more than the kind of gas.
  static const _nitroxNames = {
    'nitrox',
    'ean',
    'eanx',
    'enriched air',
    'ナイトロックス',
  };

  /// Names of the gases with helium, likewise without a mix.
  static const _heliumNames = {'trimix', 'トライミックス', 'heliox'};

  /// A height range from zero up, such as "0m ... 850m".
  static final _rangeFromZero = RegExp(
    r'^0\s*(?:m|ft)?\s*(?:\.{2,3}|…|-|–)\s*(\d+(?:[.,]\d+)?)\s*(m|ft)?$',
    caseSensitive: false,
  );

  /// The other lines the import writes, all in one block after the suit.
  static final _generatedLine = RegExp(
    r'^(?:(?:Water type|Entry type|Rating|System|Cylinder \d+ system)'
    r'(?: \(Dive Log\))?|Current|Visibility|Surface interval|'
    r'Altitude / surface pressure|Gas / computer settings): ',
  );

  /// Whether [gas] is only a gas name that the dive's cylinders cover. Any
  /// gas but air needs a cylinder [recorded] with that gas: a file with no
  /// oxygen or helium value gives a cylinder without it, and the name is then
  /// all that says otherwise.
  static bool isPlainGasName(String gas, {required RecordedGases recorded}) {
    final name = gas.trim().toLowerCase();
    return _airNames.contains(name) ||
        (recorded.nitrox && _nitroxNames.contains(name)) ||
        (recorded.helium && _heliumNames.contains(name));
  }

  /// Whether [altitude] is the lowest altitude range, the one every dive
  /// near sea level gets. It ends at or below 1000 m (3300 ft): a wider one
  /// from zero may hide a dive at altitude.
  static bool isLowestAltitudeRange(String altitude) {
    final match = _rangeFromZero.firstMatch(altitude.trim());
    final top = double.tryParse((match?[1] ?? '').replaceAll(',', '.'));
    if (match == null || top == null || top == 0) return false;
    return top <= (match[2]?.toLowerCase() == 'ft' ? 3300 : 1000);
  }

  /// [notes] without the generated lines that say nothing; the very same
  /// text when there are none. [suitLinked] is whether a wetsuit or drysuit
  /// is on the dive, which is what makes its suit line redundant, and
  /// [recorded] is as for [isPlainGasName].
  ///
  /// Only whole lines go, and only from where an earlier import wrote them:
  /// the block that ends the notes, and the suit line right before it. The
  /// same line anywhere else may be the diver's own. When the notes without
  /// them would end in another such block, one of the two is the diver's and
  /// nothing tells which, so both stay.
  static String clean(
    String notes, {
    required bool suitLinked,
    required RecordedGases recorded,
  }) {
    String run(String text) =>
        _withoutNeedless(text, suitLinked: suitLinked, recorded: recorded);
    final cleaned = run(notes);
    return run(cleaned) == cleaned ? cleaned : notes;
  }

  static String _withoutNeedless(
    String notes, {
    required bool suitLinked,
    required RecordedGases recorded,
  }) {
    final lines = notes.split('\n');
    bool blankAt(int i) => i >= lines.length || lines[i].trim().isEmpty;
    final paragraphs = _paragraphs(lines);
    if (paragraphs.isEmpty) return notes;
    final block = paragraphs.removeLast();
    if (!block.every((i) => _generatedLine.hasMatch(lines[i]))) return notes;
    final needless = {
      for (final i in block)
        if (_isNeedless(lines[i], recorded: recorded)) i,
    };
    if (needless.isEmpty) return notes;
    if (suitLinked) {
      if (_generatedSuitLine(lines, paragraphs) case final suit?) {
        needless.add(suit);
      }
    }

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

  /// [notes] with [suitLine] where the import puts it: after the comment and
  /// before the block of other generated lines.
  static String withSuitLine(String notes, String suitLine) {
    final split = notes.lastIndexOf('\n\n');
    final last = split < 0 ? notes : notes.substring(split + 2);
    if (last.isEmpty || !last.split('\n').every(_generatedLine.hasMatch)) {
      return appendMarkdownParagraph(notes, suitLine);
    }
    final comment = split < 0 ? '' : notes.substring(0, split);
    return '${appendMarkdownParagraph(comment, suitLine)}\n\n$last';
  }

  /// The line numbers of each paragraph in [lines].
  static List<List<int>> _paragraphs(List<String> lines) {
    final paragraphs = <List<int>>[];
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].trim().isEmpty) continue;
      if (i == 0 || lines[i - 1].trim().isEmpty) paragraphs.add([]);
      paragraphs.last.add(i);
    }
    return paragraphs;
  }

  /// The line of the suit paragraph an earlier import wrote, or null, where
  /// [before] are the paragraphs before a block with a needless line.
  ///
  /// It is the last of them. Only that needless line tells it from the
  /// diver's own: an import that leaves such lines out writes no needless
  /// suit line either. Of two suit paragraphs in a row both stay.
  static int? _generatedSuitLine(List<String> lines, List<List<int>> before) {
    bool isSuit(List<int> paragraph) =>
        paragraph.length == 1 &&
        _value(lines[paragraph.single], suitPrefix) != null;
    if (before.isEmpty || !isSuit(before.last)) return null;
    if (before.length > 1 && isSuit(before[before.length - 2])) return null;
    return before.last.single;
  }

  static bool _isNeedless(String line, {required RecordedGases recorded}) {
    if (_value(line, gasPrefix) case final gas?) {
      return isPlainGasName(gas, recorded: recorded);
    }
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
