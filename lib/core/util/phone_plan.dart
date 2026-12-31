/// How the country a phone number belongs to writes its numbers: its country
/// code, the digits dialled first inside the country, and how many digits
/// follow the code.
class PhonePlan {
  const PhonePlan._(this.code, this.trunkPrefix, this.lengths);

  /// The country code (ITU E.164): one, two or three digits.
  final String code;

  /// What is dialled before a number only inside the country, and left out
  /// after the country code. Empty where numbers may start with a zero of
  /// their own.
  final String trunkPrefix;

  /// The fewest and the most digits after the country code, for mobile
  /// numbers and landlines together.
  final (int, int) lengths;

  /// The plan for the country code that [digits] start with, or null when
  /// they start with none.
  static PhonePlan? of(String digits) {
    final code = _countryCode.stringMatch(digits);
    if (code == null) return null;
    return PhonePlan._(
      code,
      _keepsZero.contains(code) ? '' : _trunkPrefixes[code] ?? '0',
      _lengthsOf[code] ?? (4, 15 - code.length),
    );
  }

  /// Every country code whose lengths are known.
  static List<String> get listedCodes => [
    for (final codes in _codesByLength.values) ...codes.split(' '),
  ];
}

/// The country code a number starts with. None starts with 0.
final RegExp _countryCode = RegExp(
  r'^(?:1|7|2[07]|3[0-469]|4[013-9]|5[1-8]|6[0-6]|8[1246]|9[0-58]'
  r'|[2-9]\d{2})',
);

/// Countries whose numbers may start with a zero that is dialled from abroad
/// too: Italy (landlines), Ivory Coast, Burkina Faso, Benin, Gabon, Congo,
/// San Marino, the Vatican and Tajikistan.
const _keepsZero = {
  '39',
  '225',
  '226',
  '229',
  '241',
  '242',
  '378',
  '379',
  '992',
};

/// Prefixes other than a single 0: Hungary's.
const _trunkPrefixes = {'36': '06'};

final Map<String, (int, int)> _lengthsOf = {
  for (final MapEntry(key: lengths, value: codes) in _codesByLength.entries)
    for (final code in codes.split(' ')) code: lengths,
};

/// Country codes by the fewest and the most digits after them, from the
/// public metadata of Google's libphonenumber. Mexico (52) also has the 1
/// its mobile numbers had until 2019, and Benin (229) the 8 digits its
/// numbers had until 2024.
const Map<(int, int), String> _codesByLength = {
  (4, 5): '290',
  (4, 7): '683 690',
  (4, 11): '352',
  (4, 13): '43',
  (5, 5): '247 500 682',
  (5, 7): '676 677 678 688',
  (5, 8): '686',
  (5, 9): '27',
  (5, 10): '358 685 82',
  (5, 15): '49',
  (6, 6): '298 299 672 681 687',
  (6, 7): '597',
  (6, 9): '252 359 376 40 421 508',
  (6, 10): '53 63 880 95 98',
  (6, 12): '39',
  (7, 7): '238 239 246 248 269 291 297 501 592 673 674 679 680 691 692 960',
  (7, 8): '230 241 267 372 507 599 670 675 961 975',
  (7, 9): '220 231 254 265 354 423 46 48 595 967',
  (7, 10): '243 353',
  (7, 11): '86',
  (7, 12): '381 62',
  (8, 8):
      '216 222 223 226 227 228 232 235 236 253 257 266 268 350 356 357 '
      '370 371 373 374 382 386 389 45 47 502 503 504 505 506 509 591 '
      '598 65 689 852 853 965 968 973 974 993',
  (8, 9):
      '213 224 250 258 264 32 355 36 377 385 387 51 593 66 855 886 962 '
      '963 970 971',
  (8, 10): '20 229 378 57 60 64 850 856 964 976 977',
  (8, 12): '383 972',
  (9, 9):
      '211 212 218 221 233 237 240 242 244 245 249 251 255 256 260 261 '
      '262 263 33 34 351 375 380 41 420 56 590 594 596 61 93 94 966 992 '
      '994 995 996 998',
  (9, 10): '44 81 84 92',
  (9, 11): '31',
  (10, 10): '1 225 234 30 58 7 90 91',
  (10, 11): '52 54 55',
};
