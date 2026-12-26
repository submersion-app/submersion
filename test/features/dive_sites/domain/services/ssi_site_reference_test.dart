import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_sites/domain/services/ssi_site_reference.dart';

/// What a diver may paste to name an SSI dive site (issue #5659).
void main() {
  group('ssiSiteIdOf', () {
    for (final text in [
      '107845',
      '  107845\n',
      'https://www.scubago.com/en/explore/divesite/laje-dois-irmos-107845',
      'http://scubago.com/explore/divesite/107845',
      'https://WWW.Scubago.com/de/explore/divesite/laje-dois-irmos-107845/?utm=x#top',
      // As copied from a message, or typed: no scheme.
      'www.scubago.com/en/explore/divesite/laje-dois-irmos-107845',
      'scubago.com/explore/divesite/107845',
      'www.scubago.com/en/explore/divesite/laje-107845?ref=https://example.org',
      // An escape that is not UTF-8, as an older address writes an accent.
      'https://www.scubago.com/en/explore/divesite/laje-dois-irm%E3os-107845',
      'https://www.scubago.com/en/explore/divesite/x%FF-107845',
      // The same site, however many zeros lead its number.
      '0107845',
      'https://www.scubago.com/en/explore/divesite/laje-dois-irmos-000107845',
      // As copied with the words around it, or where a sentence ends.
      'Laje Dois Irmãos https://www.scubago.com/en/explore/divesite/laje-dois-irmos-107845',
      'See (https://www.scubago.com/en/explore/divesite/laje-dois-irmos-107845).',
      '<https://www.scubago.com/en/explore/divesite/laje-dois-irmos-107845>',
      '"https://www.scubago.com/en/explore/divesite/laje-dois-irmos-107845"',
      'www.scubago.com/en/explore/divesite/laje-107845, then the wall',
      'Dive 3 of the trip:\nhttps://www.scubago.com/en/explore/divesite/laje-107845\nBring a torch',
    ]) {
      test('reads the site from "${text.trim()}"', () {
        expect(ssiSiteIdOf(text), '107845');
      });
    }

    for (final text in [
      '',
      '   ',
      'abc',
      '12 34',
      '-5',
      '1.5',
      '1234567890123',
      'https://www.scubago.com.example/en/explore/divesite/x-107845',
      'https://evil.example/?u=https://www.scubago.com/en/explore/divesite/x-107845',
      'https://www.scubago.com/en/explore/destination/brazil-9749765',
      'https://www.scubago.com/en/explore/divesite/laje-dois-irmos',
      'ftp://www.scubago.com/en/explore/divesite/x-107845',
      'https://www.divessi.com/en/locator/divesites',
      'hello there',
      'https://www.scubago.com/en/explore/destination/x%FF-107845',
      'www.scubago.com.example/en/explore/divesite/x-107845',
      'evil.example/www.scubago.com/en/explore/divesite/x-107845',
      'www.scubago.com/en/explore/destination/brazil-9749765',
      'mailto:www.scubago.com/en/explore/divesite/x-107845',
      // A number among words names no site: only a link does there.
      'site 107845',
      'see https://evil.example/x and www.scubago.com.example/explore/divesite/x-107845',
    ]) {
      test('refuses "$text"', () {
        expect(ssiSiteIdOf(text), isNull);
      });
    }

    test('reads the first link of several', () {
      expect(
        ssiSiteIdOf(
          'https://www.scubago.com/en/explore/divesite/a-1 or '
          'https://www.scubago.com/en/explore/divesite/b-2',
        ),
        '1',
      );
    });

    test('reads a number typed in the digits of another script', () {
      // Full-width, as a Japanese or Chinese input method types them, then
      // Arabic-Indic and its eastern form.
      for (final zero in [0xFF10, 0x0660, 0x06F0]) {
        final typed = String.fromCharCodes([
          for (final unit in '0107845'.codeUnits) unit - 0x30 + zero,
        ]);
        expect(ssiSiteIdOf(' $typed '), '107845', reason: typed);
      }
    });

    test('reads a number without the zeros that lead it', () {
      expect(ssiSiteIdOf('007'), '7');
      expect(ssiSiteIdOf('000'), '0');
      expect(ssiSiteIdOf('0'), '0');
    });
  });

  test('the page of a site is on SSI\'s locator, in English', () {
    expect(
      ssiSitePageUrl('107845').toString(),
      'https://www.scubago.com/en/explore/divesite/107845',
    );
  });

  group('isSsiHost', () {
    test('takes the locator with and without www, in any case', () {
      expect(isSsiHost(Uri.parse('https://scubago.com/x')), isTrue);
      expect(isSsiHost(Uri.parse('https://WWW.SCUBAGO.COM/x')), isTrue);
    });

    test('refuses plain http and a look-alike host', () {
      expect(isSsiHost(Uri.parse('http://www.scubago.com/x')), isFalse);
      expect(
        isSsiHost(Uri.parse('https://www.scubago.com.example/x')),
        isFalse,
      );
    });
  });
}
