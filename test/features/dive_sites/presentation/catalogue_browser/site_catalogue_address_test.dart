import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_address.dart';

SiteCatalogueAddress _parse(String location) =>
    SiteCatalogueAddress.fromUri(Uri.parse(location));

void main() {
  test('the bare address is the dive sites section with no search', () {
    expect(_parse('/sites/catalogue'), const SiteCatalogueAddress());
    expect(const SiteCatalogueAddress().section, CatalogueSection.sites);
    expect(const SiteCatalogueAddress().location, '/sites/catalogue');
  });

  test('every field comes back from the location it writes', () {
    const address = SiteCatalogueAddress(
      section: CatalogueSection.wrecks,
      country: 'US',
      region: 'New Jersey',
      words: 'andrea doria',
    );

    expect(
      address.location,
      '/sites/catalogue?section=wrecks&country=US&region=New+Jersey'
      '&q=andrea+doria',
    );
    expect(_parse(address.location), address);
  });

  test('a region that needs escaping comes back as it went in', () {
    const address = SiteCatalogueAddress(
      section: CatalogueSection.sites,
      country: 'FR',
      region: 'Provence-Alpes-Côte d\'Azur & co?',
    );

    expect(_parse(address.location), address);
  });

  test('an unknown section is the dive sites section', () {
    expect(
      _parse('/sites/catalogue?section=nonsense').section,
      CatalogueSection.sites,
    );
  });

  test('a region with no country is dropped', () {
    final address = _parse('/sites/catalogue?section=wrecks&region=Florida');

    expect(address.region, isNull);
    expect(address.country, isNull);
    expect(address.section, CatalogueSection.wrecks);
  });

  test('a country code is read in upper case, and "other" as written', () {
    expect(_parse('/sites/catalogue?country=us').country, 'US');
    expect(_parse('/sites/catalogue?country=other').country, kCatalogueOther);
    expect(_parse('/sites/catalogue?country=OTHER').country, kCatalogueOther);
    expect(_parse('/sites/catalogue?country=').country, isNull);
  });

  test('blank search words are left out of the location', () {
    expect(
      const SiteCatalogueAddress(words: '  ').location,
      '/sites/catalogue',
    );
    expect(_parse('/sites/catalogue?q=').words, '');
    expect(_parse('/sites/catalogue?q=blue+hole').words, 'blue hole');
  });

  group('parent', () {
    test('of a region is its country', () {
      const address = SiteCatalogueAddress(
        section: CatalogueSection.wrecks,
        country: 'US',
        region: 'Florida',
        words: 'reef',
      );

      expect(
        address.parent,
        const SiteCatalogueAddress(
          section: CatalogueSection.wrecks,
          country: 'US',
        ),
      );
    });

    test('of a country is its section', () {
      const address = SiteCatalogueAddress(
        section: CatalogueSection.lakes,
        country: 'CH',
      );

      expect(
        address.parent,
        const SiteCatalogueAddress(section: CatalogueSection.lakes),
      );
    });

    test('of the top level is itself', () {
      const address = SiteCatalogueAddress(section: CatalogueSection.wrecks);

      expect(address.parent, address);
    });
  });

  group('copyWith', () {
    const florida = SiteCatalogueAddress(
      section: CatalogueSection.wrecks,
      country: 'US',
      region: 'Florida',
      words: 'reef',
    );

    test('keeps what it is not given', () {
      expect(florida.copyWith(), florida);
      expect(florida.copyWith(words: '').region, 'Florida');
    });

    test('can clear the country, which takes the region with it', () {
      final top = florida.copyWith(
        section: CatalogueSection.sites,
        clearCountry: true,
      );

      expect(top.section, CatalogueSection.sites);
      expect(top.country, isNull);
      expect(top.region, isNull);
    });

    test('a new country drops the region, which belonged to the old one', () {
      expect(florida.copyWith(country: 'FR').region, isNull);
      expect(florida.copyWith(country: 'US').region, 'Florida');
      expect(
        florida.copyWith(country: 'FR', region: 'Bretagne').region,
        'Bretagne',
      );
    });

    test('can clear the region alone', () {
      final country = florida.copyWith(clearRegion: true);

      expect(country.country, 'US');
      expect(country.region, isNull);
    });
  });
}
