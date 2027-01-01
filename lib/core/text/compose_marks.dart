/// The combining marks of kana and Arabic letters.
const _voiced = 0x3099;
const _semiVoiced = 0x309A;
const _madda = 0x653;
const _hamzaAbove = 0x654;
const _hamzaBelow = 0x655;

final _marks = RegExp('[\u3099\u309A\u0653-\u0655]');

/// From a hiragana letter to its katakana.
const _toKatakana = 0x60;

/// Letter and mark to the one character Unicode composes them to.
final Map<(int, int), int> _composed = Map.unmodifiable({
  for (final shift in const [0, _toKatakana]) ...{
    // ka to di, then du, de and do: each voiced letter follows its plain one.
    for (var c = 0x304B; c <= 0x3061; c += 2)
      (c + shift, _voiced): c + shift + 1,
    for (var c = 0x3064; c <= 0x3068; c += 2)
      (c + shift, _voiced): c + shift + 1,
    // ha to ho: plain, voiced, semi-voiced.
    for (var c = 0x306F; c <= 0x307B; c += 3) ...{
      (c + shift, _voiced): c + shift + 1,
      (c + shift, _semiVoiced): c + shift + 2,
    },
    (0x3046 + shift, _voiced): 0x3094 + shift, // vu
    (0x309D + shift, _voiced): 0x309E + shift, // iteration mark
  },
  for (var c = 0x30EF; c <= 0x30F2; c++) (c, _voiced): c + 8, // va to vo
  (0x627, _madda): 0x622,
  (0x627, _hamzaAbove): 0x623,
  (0x627, _hamzaBelow): 0x625,
  (0x648, _hamzaAbove): 0x624,
  (0x64A, _hamzaAbove): 0x626,
});

/// [input] with each kana or Arabic letter and the mark after it written as
/// the one character Unicode calls their equal, so the two spellings of a
/// name compare equal. Files made on a Mac often hold the two-part spelling.
///
/// These are the letters of the app's languages that `foldForSearch` leaves
/// apart: a Latin accent it drops in either spelling.
String composeMarks(String input) {
  if (!input.contains(_marks)) return input;
  final out = <int>[];
  for (final rune in input.runes) {
    final whole = out.isEmpty ? null : _composed[(out.last, rune)];
    if (whole == null) {
      out.add(rune);
    } else {
      out.last = whole;
    }
  }
  return String.fromCharCodes(out);
}
