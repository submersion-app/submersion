/// For each combining mark, the letters it joins and, in the same order, the
/// one character Unicode composes each pair to: Latin, Greek, Cyrillic, kana
/// and Arabic. Ancient Greek accents are left out. The characters are
/// matched by position, so none may be rewritten in two parts.
const _letters = <int, (String, String)>{
  0x300: (
    'AEIOUaeiouÜüNnЕИеиĒēŌōWwÂâĂăÊêÔôƠơƯưYy',
    'ÀÈÌÒÙàèìòùǛǜǸǹЀЍѐѝḔḕṐṑẀẁẦầẰằỀềỒồỜờỪừỲỳ',
  ),
  0x301: (
    'AEIOUYaeiouyCcLlNnRrSsZzÜüGgÅåÆæØø¨ΑΕΗΙΟΥΩϊαεηιϋουωϒГКгкÇçĒēÏïKkMmÕõŌōPpŨũWwÂâĂăÊêÔôƠơƯư',
    'ÁÉÍÓÚÝáéíóúýĆćĹĺŃńŔŕŚśŹźǗǘǴǵǺǻǼǽǾǿ΅ΆΈΉΊΌΎΏΐάέήίΰόύώϓЃЌѓќḈḉḖḗḮḯḰḱḾḿṌṍṒṓṔṕṸṹẂẃẤấẮắẾếỐốỚớỨứ',
  ),
  0x302: (
    'AEIOUaeiouCcGgHhJjSsWwYyZzẠạẸẹỌọ',
    'ÂÊÎÔÛâêîôûĈĉĜĝĤĥĴĵŜŝŴŵŶŷẐẑẬậỆệỘộ',
  ),
  0x303: ('ANOanoIiUuVvÂâĂăEeÊêÔôƠơƯưYy', 'ÃÑÕãñõĨĩŨũṼṽẪẫẴẵẼẽỄễỖỗỠỡỮữỸỹ'),
  0x304: (
    'AaEeIiOoUuÜüÄäȦȧÆæǪǫÖöÕõȮȯYyИиУуGgḶḷṚṛ',
    'ĀāĒēĪīŌōŪūǕǖǞǟǠǡǢǣǬǭȪȫȬȭȰȱȲȳӢӣӮӯḠḡḸḹṜṝ',
  ),
  0x306: ('AaEeGgIiOoUuУИиуЖжАаЕеȨȩẠạ', 'ĂăĔĕĞğĬĭŎŏŬŭЎЙйўӁӂӐӑӖӗḜḝẶặ'),
  0x307: (
    'CcEeGgIZzAaOoBbDdFfHhMmNnPpRrSsŚśŠšṢṣTtWwXxYyſ',
    'ĊċĖėĠġİŻżȦȧȮȯḂḃḊḋḞḟḢḣṀṁṄṅṖṗṘṙṠṡṤṥṦṧṨṩṪṫẆẇẊẋẎẏẛ',
  ),
  0x308: (
    'AEIOUaeiouyYΙΥιυϒЕІеіАаӘәЖжЗзИиОоӨөЭэУуЧчЫыHhÕõŪūWwXxt',
    'ÄËÏÖÜäëïöüÿŸΪΫϊϋϔЁЇёїӒӓӚӛӜӝӞӟӤӥӦӧӪӫӬӭӰӱӴӵӸӹḦḧṎṏṺṻẄẅẌẍẗ',
  ),
  0x309: ('AaÂâĂăEeÊêIiOoÔôƠơUuƯưYy', 'ẢảẨẩẲẳẺẻỂểỈỉỎỏỔổỞởỦủỬửỶỷ'),
  0x30A: ('AaUuwy', 'ÅåŮůẘẙ'),
  0x30B: ('OoUuУу', 'ŐőŰűӲӳ'),
  0x30C: (
    'CcDdEeLlNnRrSsTtZzAaIiOoUuÜüGgKkƷʒjHh',
    'ČčĎďĚěĽľŇňŘřŠšŤťŽžǍǎǏǐǑǒǓǔǙǚǦǧǨǩǮǯǰȞȟ',
  ),
  0x30F: ('AaEeIiOoRrUuѴѵ', 'ȀȁȄȅȈȉȌȍȐȑȔȕѶѷ'),
  0x311: ('AaEeIiOoRrUu', 'ȂȃȆȇȊȋȎȏȒȓȖȗ'),
  0x31B: ('OoUu', 'ƠơƯư'),
  0x323: (
    'BbDdHhKkLlMmNnRrSsTtVvWwZzAaEeIiOoƠơUuƯưYy',
    'ḄḅḌḍḤḥḲḳḶḷṂṃṆṇṚṛṢṣṬṭṾṿẈẉẒẓẠạẸẹỊịỌọỢợỤụỰựỴỵ',
  ),
  0x324: ('Uu', 'Ṳṳ'),
  0x325: ('Aa', 'Ḁḁ'),
  0x326: ('SsTt', 'ȘșȚț'),
  0x327: ('CcGgKkLlNnRrSsTtEeDdHh', 'ÇçĢģĶķĻļŅņŖŗŞşŢţȨȩḐḑḨḩ'),
  0x328: ('AaEeIiUuOo', 'ĄąĘęĮįŲųǪǫ'),
  0x32D: ('DdEeLlNnTtUu', 'ḒḓḘḙḼḽṊṋṰṱṶṷ'),
  0x32E: ('Hh', 'Ḫḫ'),
  0x330: ('EeIiUu', 'ḚḛḬḭṴṵ'),
  0x331: ('BbDdKkLlNnRrTtZzh', 'ḆḇḎḏḴḵḺḻṈṉṞṟṮṯẔẕẖ'),
  0x653: ('ا', 'آ'),
  0x654: ('اويەہے', 'أؤئۀۂۓ'),
  0x655: ('ا', 'إ'),
  0x3099: (
    'かきくけこさしすせそたちつてとはひふへほうゝカキクケコサシスセソタチツテトハヒフヘホウワヰヱヲヽ',
    'がぎぐげござじずぜぞだぢづでどばびぶべぼゔゞガギグゲゴザジズゼゾダヂヅデドバビブベボヴヷヸヹヺヾ',
  ),
  0x309A: ('はひふへほハヒフヘホ', 'ぱぴぷぺぽパピプペポ'),
};

/// Letter and mark to the one character they compose to.
final Map<(int, int), int> _composed = Map.unmodifiable({
  for (final MapEntry(key: mark, value: (plain, whole)) in _letters.entries)
    for (final (i, letter) in plain.runes.indexed)
      (letter, mark): whole.runes.elementAt(i),
});

/// The marks of [_letters], and the Hangul vowels and final consonants.
final _joining = RegExp(
  '[\u0300-\u0331\u0653-\u0655\u1161-\u1175\u11A8-\u11C2\u3099\u309A]',
);

// Hangul syllables are laid out by lead consonant, vowel and final consonant,
// so Unicode composes them by arithmetic.
const _firstSyllable = 0xAC00;
const _firstLead = 0x1100;
const _leads = 19;
const _firstVowel = 0x1161;
const _vowels = 21;
const _beforeFirstFinal = 0x11A7;
const _finals = 28;

int? _hangul(int before, int after) {
  final lead = before - _firstLead;
  final vowel = after - _firstVowel;
  if (lead >= 0 && lead < _leads && vowel >= 0 && vowel < _vowels) {
    return _firstSyllable + (lead * _vowels + vowel) * _finals;
  }
  final syllable = before - _firstSyllable;
  final last = after - _beforeFirstFinal;
  final open =
      syllable >= 0 &&
      syllable < _leads * _vowels * _finals &&
      syllable % _finals == 0;
  return open && last > 0 && last < _finals ? before + last : null;
}

/// [input] with each letter and the mark after it written as the one
/// character Unicode calls their equal, and Hangul letters joined into
/// syllables, so the two spellings of a name compare equal. Files made on a
/// Mac often hold the spelling in parts.
String composeMarks(String input) {
  if (!input.contains(_joining)) return input;
  final out = <int>[];
  for (final rune in input.runes) {
    final whole = out.isEmpty
        ? null
        : _composed[(out.last, rune)] ?? _hangul(out.last, rune);
    if (whole == null) {
      out.add(rune);
    } else {
      out.last = whole;
    }
  }
  return String.fromCharCodes(out);
}
