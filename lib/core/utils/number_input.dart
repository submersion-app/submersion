import 'package:submersion/core/utils/locale_number_symbols.dart';

/// Locale-aware conversion between a number and the text a diver types into a
/// form field.
///
/// `double.tryParse` implements the Dart literal grammar, so it only ever
/// accepts '.' as the decimal separator. Reading a form field with it discards
/// everything a diver in a comma-decimal locale types ("12,50" -> null), and
/// because the repositories write `Value(null)` rather than `Value.absent()`,
/// that null erases the stored value instead of leaving it alone (#1091).
///
/// The same separator problem applies to numbers a diver only reads, so the
/// display-side twin [formatDecimalForDisplay] lives here too, sharing the
/// locale cache and separator swap rather than growing a second copy of them.
///
/// The seeded text and the parser must share one convention. Seeding a field
/// with `double.toString()` and reading it back through a locale-aware parser
/// is worse than the original bug: under de/es/it, '.' is the GROUPING
/// separator, so "12.5" parses as 125. Always pair [formatDecimalForInput]
/// with [parseUserDecimal].
///
/// Read-only text is the other half of the problem and lives in
/// `number_display.dart`. Do not seed a field with a display helper or
/// render with a seeding one: the two differ on trailing zeros, which is
/// information in a rendered reading and noise in an editable field.

/// [text] with the full-width digits, separators, signs and ideographic
/// space a Japanese or Chinese IME types (`１２．５` for 12.5, #4833)
/// turned into their ASCII forms. No intl locale uses these forms, so reading
/// them changes nothing for anyone else.
///
/// Only the full-width set is folded, not every set [asciiDigits] knows: intl
/// reads Arabic-Indic and Persian digits itself under ar_EG and fa, and
/// rejects ASCII digits there.
String _foldFullWidth(String text) => String.fromCharCodes(
  text.runes.map(
    (rune) => switch (rune) {
      >= 0xFF10 && <= 0xFF19 => rune - 0xFF10 + 0x30,
      0xFF0E => 0x2E, // ．
      0xFF0C => 0x2C, // ，
      0xFF0B => 0x2B, // ＋
      0xFF0D => 0x2D, // －
      0x3000 => 0x20, // ideographic space
      _ => rune,
    },
  ),
);

/// Whether [text] contains a decimal separator: the active locale's own (such
/// as U+066B under ar_EG), or a '.' or ',' in either width, which
/// [smartParseUserDecimal] may read as one.
///
/// Tells a typed "23.0" from a typed "23" where both parse to the same value,
/// for a field that treats a whole number differently from a decimal one.
bool typedDecimalSeparator(String text) {
  final folded = _foldFullWidth(text);
  final decimalSep = localeNumberFormat().symbols.DECIMAL_SEP;
  return folded.contains('.') ||
      folded.contains(',') ||
      folded.contains(decimalSep);
}

/// The number [text] represents in the active locale, or null when [text] is
/// blank or cannot be read as a finite number.
///
/// Callers must distinguish the two null cases themselves: a blank field means
/// "no value", while unreadable text means the diver typed something that needs
/// correcting, and silently storing null there is data loss.
double? parseUserDecimal(String text) {
  final trimmed = _foldFullWidth(text).trim();
  if (trimmed.isEmpty) return null;
  if (!_groupingIsWellFormed(trimmed)) return null;
  try {
    final value = localeNumberFormat().parse(trimmed);
    // intl parses "NaN" and "Infinity" under some locales; neither survives a
    // round trip through the database as a meaningful quantity.
    return value.isFinite ? value.toDouble() : null;
  } on FormatException {
    return null;
  }
}

/// [parseUserDecimal], but additionally corrects the one keystroke that is
/// unambiguously a wrong decimal separator rather than a malformed grouping
/// one -- a diver typing "." on a device whose keyboard offers it under a
/// comma-decimal locale, or vice versa (issue #1876).
///
/// Safe by construction rather than by convention: a genuine grouping
/// separator is always followed by a group of exactly three digits (`1.234`),
/// so a lone occurrence of the *other* separator followed by any digit count
/// other than three cannot be a grouping separator under this locale's own
/// rules. There is nothing left to guess between in that case, unlike #1091
/// (an *ambiguous* "6,4" that intl used to silently misread as 64). The
/// genuinely ambiguous three-digit case is left to [parseUserDecimal], which
/// returns null for it exactly as before.
double? smartParseUserDecimal(String text) {
  final direct = parseUserDecimal(text);
  if (direct != null) return direct;
  final corrected = _withLocaleSeparator(text);
  return corrected == null ? null : parseUserDecimal(corrected);
}

/// [text] with its one wrong decimal separator replaced by the active locale's
/// own, or null when it holds no unambiguously wrong one. See
/// [smartParseUserDecimal] for what makes it unambiguous.
String? _withLocaleSeparator(String text) {
  final trimmed = _foldFullWidth(text).trim();
  final decimalSep = localeNumberFormat().symbols.DECIMAL_SEP;
  final otherSep = decimalSep == ',' ? '.' : ',';
  // Already uses the locale's own decimal separator and still failed to
  // parse (e.g. two separators, or non-digit noise) -- genuinely unreadable.
  if (trimmed.contains(decimalSep)) return null;
  if (otherSep.allMatches(trimmed).length != 1) return null;

  final sepIndex = trimmed.indexOf(otherSep);
  final fractionDigits = trimmed.length - sepIndex - 1;
  if (fractionDigits == 3) return null; // the one genuinely ambiguous shape

  return trimmed.replaceFirst(otherSep, decimalSep);
}

/// Whether any grouping separators in [text] sit where grouping could actually
/// put them (leading group of 1 to 3 digits, every later group exactly 3).
///
/// intl's parser is lenient about this, so it reads en_US "6,4" as 64. That
/// silently records a number the diver never typed, which is the failure this
/// whole file exists to stop, so ambiguous input is treated as unreadable
/// instead of guessed. A diver in a comma-decimal locale using an
/// English-language device would otherwise log 64 m of visibility for "6,4".
bool _groupingIsWellFormed(String text) {
  final symbols = localeNumberFormat().symbols;
  final groupSep = symbols.GROUP_SEP;
  if (groupSep.isEmpty) return true;

  final decimalIndex = text.indexOf(symbols.DECIMAL_SEP);
  // Grouping never follows the decimal separator, yet intl skips one there
  // too, reading de "12,5.6" as 12.56.
  if (decimalIndex >= 0 &&
      text.substring(decimalIndex + 1).contains(groupSep)) {
    return false;
  }
  var integerPart = decimalIndex >= 0 ? text.substring(0, decimalIndex) : text;

  // Where the locale groups with a space it is a narrow no-break one, but a
  // keyboard or a paste produces any of the space-like characters and intl
  // accepts them all. Dart's \s covers the Unicode Zs category, which
  // normalises every variant before the positions are checked.
  if (groupSep.trim().isEmpty) {
    integerPart = integerPart.replaceAll(RegExp(r'\s'), groupSep);
  }
  if (!integerPart.contains(groupSep)) return true;

  final groups = integerPart
      .replaceAll(symbols.MINUS_SIGN, '')
      .replaceAll('-', '')
      .split(groupSep);
  if (groups.first.isEmpty || groups.first.length > 3) return false;
  return groups.skip(1).every((group) => group.length == 3);
}

/// The whole number [text] represents in the active locale, or null when
/// [text] is blank, unreadable, or carries a fractional part.
///
/// A fraction is rejected rather than rounded: the fields that use this hold
/// counts and durations, and rounding a diver's "12,5" would store a number
/// they never typed.
int? parseUserInt(String text) {
  final value = parseUserDecimal(text);
  if (value == null || value != value.roundToDouble()) return null;
  return value.toInt();
}

/// The text a field should show when it is handed [seeded], the text of its
/// new value, while it holds [typed].
///
/// A field that is handed back every number it reports has to keep what the
/// diver typed when that already means the new value. Showing [seeded] whenever
/// the two strings differ takes the separator away from a diver who has
/// backspaced 1.3 to "1." and is about to type a 5, which then makes 15
/// (#6173).
///
/// A wrong decimal separator is still corrected in the kept text. Left alone,
/// "0.75" under a comma locale becomes 755 with one more digit, because
/// "0.755" reads as grouping.
String reseededText(String typed, String seeded) {
  final value = smartParseUserDecimal(typed);
  if (value == null || value != smartParseUserDecimal(seeded)) return seeded;
  if (parseUserDecimal(typed) != null) return typed;
  return _withLocaleSeparator(typed) ?? seeded;
}

/// [parseUserInt], with [smartParseUserDecimal]'s correction of one
/// unambiguous wrong-separator keystroke. A fraction is still rejected, not
/// rounded, for the same reason as [parseUserInt].
int? smartParseUserInt(String text) {
  final value = smartParseUserDecimal(text);
  if (value == null || value != value.roundToDouble()) return null;
  return value.toInt();
}

/// [value] rendered for seeding an editable field, in the active locale's
/// decimal convention and without grouping separators.
///
/// Grouping is omitted deliberately: a seeded "1 250,75" carries a narrow
/// no-break space that is awkward to edit and easy to break by hand.
///
/// The digits come from [double.toString], which yields the shortest decimal
/// that reads back as the same double, and only the separator is localised.
/// The value is first rounded to 15 significant digits, which keeps every
/// digit of anything a diver typed but drops floating-point noise, so a
/// downloaded 55% He seeds "55" rather than "55.00000000000001" (#2032).
/// NumberFormat is the wrong tool for the digits here: it renders the exact
/// binary value, so raising its 3-digit cap far enough to stop it rounding
/// 12.345678 to 12.346 makes it start emitting noise instead (12.05 becomes
/// "12.050000000000001"). Callers wanting fewer decimals round before calling.
String formatDecimalForInput(double value) {
  if (!value.isFinite) return '';
  return localiseDoubleText(value, stripTrailingZero: true);
}

/// [value] rounded to [fractionDigits] and rendered for seeding, with trailing
/// zeros dropped (12.0 seeds as "12", not "12.0").
///
/// Most converted fields want this: a unit conversion such as kg to lbs leaves
/// a long fractional tail that would otherwise leak into the field.
String formatRoundedForInput(double value, int fractionDigits) {
  if (!value.isFinite) return '';
  return formatDecimalForInput(
    double.parse(value.toStringAsFixed(fractionDigits)),
  );
}

/// [value] rendered for seeding with exactly [fractionDigits] decimals, keeping
/// trailing zeros (2 seeds as "2.0" at one digit).
///
/// Distinct from [formatRoundedForInput] on purpose. The two differ only in
/// trailing zeros, which is precisely why they belong side by side: the dive
/// log seeds at a pinned precision and its displayed "2.0" is load-bearing,
/// while every other field drops the zero. Keeping both here stops per-widget
/// copies from drifting apart.
String formatFixedForInput(double value, int fractionDigits) {
  if (!value.isFinite) return '';
  return localiseNumberSeparators(value.toStringAsFixed(fractionDigits));
}
