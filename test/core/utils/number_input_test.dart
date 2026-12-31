import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:submersion/core/utils/number_input.dart';

void main() {
  // parseUserDecimal/formatDecimalForInput resolve against Intl.defaultLocale,
  // a process global the app sets from the diver's locale (lib/app.dart). Pin
  // it per test so these assertions do not ride on intl's implicit fallback.
  // Number symbols are statically bundled, so no async initialization is
  // needed here - unlike date formatting.
  late String? previousLocale;

  setUp(() {
    previousLocale = Intl.defaultLocale;
  });

  tearDown(() {
    Intl.defaultLocale = previousLocale;
  });

  group('parseUserDecimal', () {
    test('reads a comma decimal separator under a comma locale (#1091)', () {
      Intl.defaultLocale = 'fr';
      expect(parseUserDecimal('12,50'), 12.5);
    });

    test('reads a dot decimal separator under a dot locale', () {
      Intl.defaultLocale = 'en_US';
      expect(parseUserDecimal('12.50'), 12.5);
    });

    test('reads a plain integer under every supported locale', () {
      for (final locale in ['en_US', 'fr', 'de', 'es', 'it', 'nl', 'pt']) {
        Intl.defaultLocale = locale;
        expect(parseUserDecimal('1250'), 1250.0, reason: 'locale $locale');
      }
    });

    // A Japanese or Chinese IME in full-width mode types these (#4833).
    test('reads full-width digits and separators', () {
      Intl.defaultLocale = 'ja';
      expect(parseUserDecimal('\uff11\uff12\uff0e\uff15'), 12.5);
      expect(parseUserDecimal('\uff11\uff0c\uff12\uff15\uff10'), 1250);
      expect(parseUserDecimal('\uff0d\uff12\uff0e\uff15'), -2.5);
      expect(parseUserDecimal('\u3000\uff18\u3000'), 8);
    });

    // intl reads these locales' own digits; folding them to ASCII would
    // hide them from it (#4833 review).
    test('leaves Arabic-Indic and Persian digits to their own locales', () {
      Intl.defaultLocale = 'ar_EG';
      expect(parseUserDecimal('\u0661\u0662\u066b\u0665'), 12.5);
      Intl.defaultLocale = 'fa';
      expect(parseUserDecimal('\u06f1\u06f2\u066b\u06f5'), 12.5);
    });

    test('folds full-width input under a comma locale too', () {
      Intl.defaultLocale = 'fr';
      expect(parseUserDecimal('\uff11\uff12\uff0c\uff15'), 12.5);
    });

    test('the smart parser folds full-width input before correcting', () {
      Intl.defaultLocale = 'fr';
      expect(smartParseUserDecimal('\uff11\uff12\uff0e\uff15'), 12.5);
    });

    test('ignores surrounding whitespace', () {
      Intl.defaultLocale = 'fr';
      expect(parseUserDecimal('  12,50  '), 12.5);
    });

    test('returns null for blank input', () {
      Intl.defaultLocale = 'fr';
      expect(parseUserDecimal(''), isNull);
      expect(parseUserDecimal('   '), isNull);
    });

    test('returns null rather than throwing on unparseable input', () {
      Intl.defaultLocale = 'fr';
      expect(parseUserDecimal('abc'), isNull);
      expect(parseUserDecimal('12,,50'), isNull);
    });

    test('rejects a separator sitting where no grouping could put it', () {
      // "6,4" is not a number in en_US: ',' groups thousands there, and
      // guessing it means 64 silently records a measurement the diver never
      // took. Ambiguous input is unknown, not a guess (#1091).
      Intl.defaultLocale = 'en_US';
      expect(parseUserDecimal('6,4'), isNull);
      expect(parseUserDecimal('1,25'), isNull);
      Intl.defaultLocale = 'de';
      expect(parseUserDecimal('6.4'), isNull);
    });

    test('accepts well-formed grouping', () {
      Intl.defaultLocale = 'en_US';
      expect(parseUserDecimal('1,250'), 1250);
      expect(parseUserDecimal('1,250,000'), 1250000);
      expect(parseUserDecimal('1,250.75'), 1250.75);
      Intl.defaultLocale = 'de';
      expect(parseUserDecimal('1.250'), 1250);
      expect(parseUserDecimal('1.250,75'), 1250.75);
      Intl.defaultLocale = 'fr';
      // A pasted French amount groups with a space.
      expect(parseUserDecimal('1 250,75'), 1250.75);
    });

    test('returns null for non-finite input', () {
      Intl.defaultLocale = 'en_US';
      expect(parseUserDecimal('NaN'), isNull);
      expect(parseUserDecimal('Infinity'), isNull);
    });
  });

  group('parseUserInt', () {
    test('reads a plain integer under every supported locale', () {
      for (final locale in ['en_US', 'fr', 'de', 'es', 'it', 'nl', 'pt']) {
        Intl.defaultLocale = locale;
        expect(parseUserInt('1250'), 1250, reason: 'locale $locale');
      }
    });

    test('reads a grouped integer using the locale grouping separator', () {
      Intl.defaultLocale = 'de';
      expect(parseUserInt('1.250'), 1250);
      Intl.defaultLocale = 'en_US';
      expect(parseUserInt('1,250'), 1250);
    });

    test('rejects a fractional value rather than rounding it', () {
      // Counts and durations are whole by definition; silently rounding a
      // diver's "12,5" would invent data they did not enter.
      Intl.defaultLocale = 'fr';
      expect(parseUserInt('12,5'), isNull);
      Intl.defaultLocale = 'en_US';
      expect(parseUserInt('12.5'), isNull);
    });

    test('returns null for blank and unreadable input', () {
      Intl.defaultLocale = 'fr';
      expect(parseUserInt(''), isNull);
      expect(parseUserInt('   '), isNull);
      expect(parseUserInt('abc'), isNull);
    });

    test('keeps a negative value', () {
      Intl.defaultLocale = 'fr';
      expect(parseUserInt('-3'), -3);
    });
  });

  group('formatDecimalForInput', () {
    test('uses the locale decimal separator', () {
      Intl.defaultLocale = 'fr';
      expect(formatDecimalForInput(12.5), '12,5');
      Intl.defaultLocale = 'en_US';
      expect(formatDecimalForInput(12.5), '12.5');
    });

    test('omits grouping separators so the text stays easy to edit', () {
      Intl.defaultLocale = 'de';
      expect(formatDecimalForInput(1250.5), '1250,5');
      Intl.defaultLocale = 'en_US';
      expect(formatDecimalForInput(1250.5), '1250.5');
    });

    test('renders a whole number without a trailing decimal separator', () {
      Intl.defaultLocale = 'en_US';
      expect(formatDecimalForInput(1250), '1250');
      Intl.defaultLocale = 'fr';
      expect(formatDecimalForInput(1250), '1250');
    });

    test('keeps cent precision', () {
      Intl.defaultLocale = 'en_US';
      expect(formatDecimalForInput(12.05), '12.05');
    });

    test('does not silently truncate precision', () {
      // NumberFormat.decimalPattern() caps fraction digits at 3 by default.
      // Seeding a field must not quietly round the diver's stored value:
      // callers that want fewer decimals round before calling.
      Intl.defaultLocale = 'en_US';
      expect(formatDecimalForInput(12.345678), '12.345678');
      expect(formatDecimalForInput(2.7215420), anyOf('2.721542', '2.72154200'));
    });

    test('drops floating-point noise from a percentage that round-tripped '
        'through a fraction (#2032)', () {
      // Every native bridge hands a gas mix over as fraction * 100, and the
      // Shearwater parser built that fraction as percent / 100.0. The round
      // trip misses the integer in both directions.
      const heNoisyUp = 55 / 100.0 * 100.0;
      const heNoisyDown = 29 / 100.0 * 100.0;
      expect(heNoisyUp, isNot(55.0), reason: 'guard: the input must be noisy');
      expect(
        heNoisyDown,
        isNot(29.0),
        reason: 'guard: the input must be noisy',
      );

      Intl.defaultLocale = 'en_US';
      expect(formatDecimalForInput(heNoisyUp), '55');
      expect(formatDecimalForInput(heNoisyDown), '29');
      expect(formatDecimalForInput(-heNoisyUp), '-55');
      expect(formatDecimalForInput(0.1 + 0.2), '0.3');
      Intl.defaultLocale = 'de';
      expect(formatDecimalForInput(0.1 + 0.2), '0,3');
    });

    test('keeps every digit of a value with up to fifteen significant '
        'digits', () {
      // Fifteen is DBL_DIG: every decimal that short round-trips through a
      // double exactly, so noise removal must never cost one of its digits.
      Intl.defaultLocale = 'en_US';
      expect(formatDecimalForInput(12.3456789012), '12.3456789012');
      expect(formatDecimalForInput(-122.1234567), '-122.1234567');
      expect(formatDecimalForInput(123456789.12345), '123456789.12345');
      expect(formatDecimalForInput(123456789.123456), '123456789.123456');
      expect(formatDecimalForInput(0.123456789012345), '0.123456789012345');
    });

    test('seeds negative zero as plain zero', () {
      // A slightly negative value rounded to fixed decimals comes back as
      // -0.0 ("-0.04" at one digit is "-0.0"), and "-0" is not a value any
      // diver would type or expect to see in a field.
      Intl.defaultLocale = 'en_US';
      expect(formatDecimalForInput(-0.0), '0');
      expect(formatRoundedForInput(-0.04, 1), '0');
    });

    test('drops noise left by a chained unit conversion', () {
      // metres -> feet -> metres, the kind of multi-step path a seeded field
      // can sit at the end of.
      Intl.defaultLocale = 'en_US';
      for (var tenths = 0; tenths <= 3000; tenths++) {
        final metres = tenths / 10.0;
        final seeded = formatDecimalForInput(metres * 3.28084 / 3.28084);
        expect(seeded, formatDecimalForInput(metres), reason: '$metres m');
      }
    });
  });

  group('formatRoundedForInput', () {
    test('rounds to the requested precision and drops trailing zeros', () {
      Intl.defaultLocale = 'en_US';
      expect(formatRoundedForInput(12.44, 1), '12.4');
      expect(formatRoundedForInput(12.46, 1), '12.5');
      expect(formatRoundedForInput(12.0, 1), '12');
      expect(formatRoundedForInput(1250.6, 0), '1251');
    });

    test('rounds the double, not the decimal literal', () {
      // 12.45 is really 12.4499999999999993 as a double, so it rounds down.
      // Asserted rather than avoided: this matches the toStringAsFixed the
      // per-widget seed helpers already used, so seeds are unchanged.
      Intl.defaultLocale = 'en_US';
      expect(formatRoundedForInput(12.45, 1), '12.4');
    });

    test('uses the locale decimal separator', () {
      Intl.defaultLocale = 'fr';
      expect(formatRoundedForInput(12.46, 1), '12,5');
    });
  });

  group('formatFixedForInput', () {
    test('keeps exactly the requested decimals, trailing zeros included', () {
      // The dive log seeds weight and depth fields at a pinned precision, and
      // the displayed "2.0" is asserted by existing tests.
      Intl.defaultLocale = 'en_US';
      expect(formatFixedForInput(2, 1), '2.0');
      expect(formatFixedForInput(28.44, 1), '28.4');
      expect(formatFixedForInput(1250, 0), '1250');
    });

    test('uses the locale decimal separator', () {
      Intl.defaultLocale = 'de';
      expect(formatFixedForInput(2, 1), '2,0');
    });

    test('round trips back through parseUserDecimal', () {
      for (final locale in ['en_US', 'fr', 'de', 'es']) {
        Intl.defaultLocale = locale;
        expect(
          parseUserDecimal(formatFixedForInput(12.5, 1)),
          12.5,
          reason: 'locale $locale',
        );
      }
    });
  });

  group('locale cache', () {
    test('a locale change takes effect immediately', () {
      // The helpers cache their NumberFormat, and Intl.defaultLocale is a
      // mutable process global, so a stale cache would silently format and
      // parse against the previous diver's locale.
      Intl.defaultLocale = 'en_US';
      expect(formatDecimalForInput(12.5), '12.5');
      expect(parseUserDecimal('12.5'), 12.5);

      Intl.defaultLocale = 'fr';
      expect(formatDecimalForInput(12.5), '12,5');
      expect(parseUserDecimal('12,5'), 12.5);
      expect(parseUserDecimal('12.5'), isNull);

      Intl.defaultLocale = 'en_US';
      expect(formatDecimalForInput(12.5), '12.5');
      expect(parseUserDecimal('12,5'), isNull);
    });
  });

  group('round trip', () {
    // The regression guard for the trap that makes this bug dangerous to fix
    // naively: seeding a field with double.toString() ('12.5') and reading it
    // back with a locale-aware parser silently yields 125.0 under de/es/it,
    // where '.' is the GROUPING separator. Seeding and parsing must therefore
    // share one convention.
    test('survives format -> parse under every supported locale', () {
      const locales = [
        'en_US',
        'fr',
        'de',
        'es',
        'it',
        'nl',
        'pt',
        'zh',
        'ja',
        'hu',
        'ar',
        'he',
      ];
      const values = [
        12.5,
        1250.0,
        1250.75,
        0.5,
        0.05,
        99999.99,
        0.0,
        12.345678,
        -2.5,
        -1250.0,
      ];

      for (final locale in locales) {
        Intl.defaultLocale = locale;
        for (final value in values) {
          expect(
            parseUserDecimal(formatDecimalForInput(value)),
            value,
            reason: 'locale $locale, value $value',
          );
        }
      }
    });
  });

  group('smartParseUserDecimal', () {
    test('reads whatever parseUserDecimal already reads', () {
      Intl.defaultLocale = 'de';
      expect(smartParseUserDecimal('12,5'), 12.5);
    });

    test('corrects a dot typed under a comma-decimal locale (#1876)', () {
      Intl.defaultLocale = 'de';
      expect(smartParseUserDecimal('14.8'), 14.8);
      expect(smartParseUserDecimal('0.5'), 0.5);
      expect(smartParseUserDecimal('123.45'), 123.45);
    });

    test('corrects a comma typed under a dot-decimal locale', () {
      Intl.defaultLocale = 'en_US';
      expect(smartParseUserDecimal('14,8'), 14.8);
    });

    test(
      'leaves a well-formed grouped integer alone rather than reinterpreting '
      'it as a decimal',
      () {
        Intl.defaultLocale = 'de';
        // "12.500" is already a valid German thousands grouping (twelve
        // thousand five hundred); parseUserDecimal reads it directly, so
        // there is nothing here for the correction to even consider.
        expect(smartParseUserDecimal('12.500'), 12500.0);
      },
    );

    test('refuses the one genuinely ambiguous shape: an invalid grouping whose '
        'swap would read as exactly three fraction digits', () {
      Intl.defaultLocale = 'de';
      // "1234.500" is not well-formed grouping (a leading group of 4), so
      // parseUserDecimal already refuses it. Swapping to "1234,500" would
      // parse cleanly, but three digits after the swapped separator is the
      // one shape that could also have been a (malformed) grouping, so
      // this is left unreadable rather than guessed.
      expect(smartParseUserDecimal('1234.500'), isNull);
    });

    test('does not correct a second, genuinely malformed separator', () {
      Intl.defaultLocale = 'de';
      expect(smartParseUserDecimal('1.2.3'), isNull);
    });

    test('blank text is not a value to correct', () {
      Intl.defaultLocale = 'de';
      expect(smartParseUserDecimal(''), isNull);
      expect(smartParseUserDecimal('   '), isNull);
    });
  });

  group('grouping separator after the decimal separator', () {
    test('is unreadable rather than silently dropped', () {
      // intl skips a grouping separator anywhere, so under de "12,5.6" read
      // as 12.56: a number the diver never typed (#1900).
      Intl.defaultLocale = 'de';
      expect(parseUserDecimal('12,5.6'), isNull);
      expect(parseUserDecimal('1.234,5.6'), isNull);
      Intl.defaultLocale = 'en_US';
      expect(parseUserDecimal('12.5,6'), isNull);
    });

    test('leaves well-formed grouping alone', () {
      Intl.defaultLocale = 'de';
      expect(parseUserDecimal('1.234,56'), 1234.56);
    });
  });

  group('smartParseUserInt', () {
    test('reads a whole number', () {
      Intl.defaultLocale = 'de';
      expect(smartParseUserInt('42'), 42);
    });

    test('returns null for blank input', () {
      Intl.defaultLocale = 'de';
      expect(smartParseUserInt('  '), isNull);
    });

    test('rejects a fraction, including a corrected wrong separator', () {
      Intl.defaultLocale = 'de';
      expect(smartParseUserInt('12,5'), isNull);
      // "12.5" is corrected to 12,5 by the smart parser, still a fraction.
      expect(smartParseUserInt('12.5'), isNull);
    });

    test('accepts a corrected separator that yields a whole value', () {
      Intl.defaultLocale = 'de';
      expect(smartParseUserInt('12.0'), 12);
    });

    test('returns null for garbage', () {
      Intl.defaultLocale = 'en_US';
      expect(smartParseUserInt('abc'), isNull);
    });
  });

  group('typedDecimalSeparator', () {
    test('finds the dot and the comma under any locale', () {
      Intl.defaultLocale = 'en_US';
      expect(typedDecimalSeparator('23.0'), isTrue);
      expect(typedDecimalSeparator('23,0'), isTrue);
      Intl.defaultLocale = 'de';
      expect(typedDecimalSeparator('23,0'), isTrue);
      expect(typedDecimalSeparator('23.0'), isTrue);
    });

    test("finds the locale's own separator (#5430 review)", () {
      Intl.defaultLocale = 'ar_EG';
      expect(typedDecimalSeparator('\u0662\u0663\u066b\u0660'), isTrue);
    });

    test('finds full-width separators', () {
      Intl.defaultLocale = 'ja';
      expect(typedDecimalSeparator('\uff12\uff13\uff0e\uff10'), isTrue);
      expect(typedDecimalSeparator('\uff12\uff13\uff0c\uff10'), isTrue);
    });

    test('a whole number has none', () {
      Intl.defaultLocale = 'ar_EG';
      expect(typedDecimalSeparator('\u0662\u0663'), isFalse);
      Intl.defaultLocale = 'en_US';
      expect(typedDecimalSeparator('23'), isFalse);
      expect(typedDecimalSeparator(''), isFalse);
    });
  });

  group('reseededText (#6173)', () {
    test('keeps another spelling of the same number', () {
      Intl.defaultLocale = 'en_US';
      for (final text in ['1', '1.', '1.0', '01']) {
        expect(reseededText(text, '1'), text);
      }
      Intl.defaultLocale = 'de';
      expect(reseededText('1,', '1'), '1,');
      expect(reseededText('1,30', '1,3'), '1,30');
    });

    test('corrects a wrong separator in the text it keeps', () {
      Intl.defaultLocale = 'de';
      expect(reseededText('1.', '1'), '1,');
      expect(reseededText('1.0', '1'), '1,0');
      expect(reseededText('0.75', '0,75'), '0,75');
      Intl.defaultLocale = 'en_US';
      expect(reseededText('1,', '1'), '1.');
    });

    test('gives way to a different number', () {
      Intl.defaultLocale = 'en_US';
      expect(reseededText('1.', '1.3'), '1.3');
      expect(reseededText('1.35', '1.4'), '1.4');
    });

    test('gives way when either side is blank or unreadable', () {
      Intl.defaultLocale = 'en_US';
      expect(reseededText('', '1'), '1');
      expect(reseededText('1..8', '1'), '1');
      expect(reseededText('1', ''), '');
      expect(reseededText('1..8', ''), '');
    });
  });
}
