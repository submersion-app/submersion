import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_centers/data/services/osm_place_reader.dart';
import 'package:submersion/features/dive_centers/domain/entities/osm_place.dart';

/// One entry of a Nominatim `jsonv2` answer, a dive shop unless told
/// otherwise.
Map<String, Object?> _hit({
  String category = 'shop',
  String type = 'scuba_diving',
  String name = 'Pro Dive',
  Map<String, Object?>? address,
  Map<String, Object?>? extratags,
}) => {
  'lat': '-16.9203',
  'lon': '145.7710',
  'category': category,
  'type': type,
  'name': name,
  'display_name': '$name, Somewhere',
  'address': ?address,
  'extratags': extratags,
};

OsmPlace _read(Map<String, Object?> hit) => readOsmPlaces([hit]).single;

/// Reads dive centers out of an OpenStreetMap search (issue #4663).
void main() {
  test('reads every field', () {
    final place = _read(
      _hit(
        name: 'Pro Dive Cairns',
        address: {
          'house_number': '116',
          'road': 'Spence Street',
          'city': 'Cairns City',
          'state': 'Queensland',
          'postcode': '4870',
          'country': 'Australia',
          'country_code': 'au',
        },
        extratags: {
          'phone': '+61 7 4031 5255',
          'email': 'info@prodive.example',
          'website': 'https://prodive.example',
          'opening_hours': 'Mo-Su 08:00-17:00',
        },
      ),
    );

    expect(
      place,
      const OsmPlace(
        name: 'Pro Dive Cairns',
        isDiveBusiness: true,
        street: '116 Spence Street',
        city: 'Cairns City',
        stateProvince: 'Queensland',
        postalCode: '4870',
        country: 'Australia',
        latitude: -16.9203,
        longitude: 145.7710,
        phone: '+61 7 4031 5255',
        email: 'info@prodive.example',
        website: 'https://prodive.example',
        openingHours: 'Mo-Su 08:00-17:00',
      ),
    );
    expect(
      place.addressLine,
      '116 Spence Street, Cairns City, Queensland, Australia',
    );
  });

  test('a place with no address or contact tags has none', () {
    final place = _read(_hit());

    expect(place.addressLine, isEmpty);
    expect(place.street, isNull);
    expect(place.phone, isNull);
    expect(place.openingHours, isNull);
  });

  group('the house number', () {
    String? street(String countryCode) => _read(
      _hit(
        address: {
          'house_number': '12',
          'road': 'Main Road',
          'country_code': countryCode,
        },
      ),
    ).street;

    test('follows the road by default', () {
      expect(street('de'), 'Main Road 12');
      expect(street('eg'), 'Main Road 12');
    });

    for (final code in ['us', 'ca', 'gb', 'ie', 'au', 'nz', 'fr']) {
      test('comes before the road in $code', () {
        expect(street(code), '12 Main Road');
      });
    }

    test('is not filled without a road', () {
      expect(_read(_hit(address: {'house_number': '12'})).street, isNull);
    });
  });

  test('city falls back to town, village, then municipality', () {
    String? city(Map<String, Object?> address) =>
        _read(_hit(address: address)).city;

    const all = {'city': 'A', 'town': 'B', 'village': 'C', 'municipality': 'D'};
    expect(city(all), 'A');
    expect(city({...all}..remove('city')), 'B');
    expect(city({'village': 'C', 'municipality': 'D'}), 'C');
    expect(city({'municipality': 'D'}), 'D');
  });

  test('the state skips one that restates the country', () {
    final place = _read(
      _hit(
        address: {
          'state': 'Metropolitan France',
          'province': 'Var',
          'country': 'France',
        },
      ),
    );

    expect(place.stateProvince, 'Var');
    expect(
      _read(_hit(address: {'region': 'Algarve'})).stateProvince,
      'Algarve',
    );
  });

  group('contact tags', () {
    OsmPlace tagged(Map<String, Object?> tags) => _read(_hit(extratags: tags));

    test('back up the plain ones', () {
      expect(tagged({'phone': '1', 'contact:phone': '2'}).phone, '1');
      expect(tagged({'contact:phone': '2', 'contact:mobile': '3'}).phone, '2');
      expect(tagged({'contact:mobile': '3'}).phone, '3');
      expect(tagged({'contact:email': 'a@b.example'}).email, 'a@b.example');
      expect(
        tagged({'contact:website': 'a.example', 'url': 'b.example'}).website,
        'a.example',
      );
      expect(tagged({'url': 'b.example'}).website, 'b.example');
    });

    // Issue #5660.
    test('give the WhatsApp number apart from the phone', () {
      final place = tagged({
        'phone': '+62 361 555 0188',
        'contact:whatsapp': '+62 812 3456 7890; +62 813',
        'whatsapp': '+62 814',
      });
      expect(place.phone, '+62 361 555 0188');
      expect(place.whatsapp, '+62 812 3456 7890');
      expect(tagged({'whatsapp': '+62 814'}).whatsapp, '+62 814');
      expect(tagged({'phone': '1', 'contact:mobile': '2'}).whatsapp, isNull);
      expect(
        tagged({'whatsapp': 'https://wa.me/message/ABCDEF'}).whatsapp,
        'https://wa.me/message/ABCDEF',
      );
      // In Arabic digits.
      final arabic = '+${String.fromCharCodes([0x662, 0x660, 0x661])}';
      expect(tagged({'whatsapp': arabic}).whatsapp, arabic);
    });

    // Mappers also use the tag to say only that a place is on WhatsApp.
    test('give no WhatsApp number from a yes', () {
      expect(tagged({'whatsapp': 'yes'}).whatsapp, isNull);
      expect(
        tagged({'contact:whatsapp': 'yes', 'whatsapp': '+62 814'}).whatsapp,
        '+62 814',
      );
    });

    test('with several values keep the first', () {
      final place = tagged({
        'phone': '+49 1; +49 2',
        'email': 'a@b.example;c@d.example',
        'website': ' https://a.example ; https://b.example',
      });

      expect(place.phone, '+49 1');
      expect(place.email, 'a@b.example');
      expect(place.website, 'https://a.example');
    });

    test('keep a semicolon that is part of a website', () {
      const address = 'https://a.example/page;jsessionid=1?id=7';
      expect(tagged({'website': address}).website, address);
      expect(
        tagged({'website': '$address; https://b.example'}).website,
        address,
      );
      expect(
        tagged({'website': 'a.example; www.b.example'}).website,
        'a.example',
      );
      expect(tagged({'website': 'a.example;b.example/c'}).website, 'a.example');
      expect(tagged({'website': 'a.example;'}).website, 'a.example');
      expect(
        tagged({'website': 'https://a.example;HTTPS://b.example'}).website,
        'https://a.example',
      );
    });

    test('that are blank fall through and are no value', () {
      expect(tagged({'phone': ' ; ', 'contact:phone': '2'}).phone, '2');
      expect(tagged({'phone': ' ; '}).phone, isNull);
      expect(tagged({'opening_hours': '  '}).openingHours, isNull);
    });

    test('keep the whole of the opening hours', () {
      expect(
        tagged({
          'opening_hours': 'Mo-Fr 10:00-18:00; Sa 10:00-13:00',
        }).openingHours,
        'Mo-Fr 10:00-18:00; Sa 10:00-13:00',
      );
    });
  });

  test('roads, reefs and towns are dropped', () {
    for (final category in ['highway', 'natural', 'place', 'boundary']) {
      expect(readOsmPlaces([_hit(category: category)]), isEmpty);
    }
  });

  test('a tagged dive site is dropped', () {
    for (final tag in ['divespot', 'depth', 'maxdepth', 'entry']) {
      expect(
        readOsmPlaces([
          _hit(
            category: 'tourism',
            type: 'attraction',
            extratags: {'scuba_diving:$tag': '30'},
          ),
        ]),
        isEmpty,
        reason: tag,
      );
    }
  });

  group('a dive business', () {
    for (final (category, type, tags, expected) in [
      ('amenity', 'dive_centre', <String, Object?>{}, true),
      ('shop', 'scuba_diving', <String, Object?>{}, true),
      ('club', 'scuba_diving', <String, Object?>{}, true),
      ('shop', 'sports', {'sport': 'swimming; scuba_diving'}, true),
      ('office', 'company', {'scuba_diving:courses': 'yes'}, true),
      ('craft', 'yes', {'sport': 'scuba_diving'}, true),
      ('tourism', 'hotel', {'sport': 'scuba_diving'}, false),
      ('leisure', 'sports_centre', {'sport': 'scuba_diving'}, false),
      ('building', 'yes', <String, Object?>{}, false),
      ('amenity', 'bar', <String, Object?>{}, false),
      ('shop', 'sports', {'sport': 'not_scuba_diving'}, false),
    ]) {
      test('$category=$type with $tags: $expected', () {
        final place = _read(
          _hit(category: category, type: type, extratags: tags),
        );
        expect(place.isDiveBusiness, expected);
      });
    }
  });

  test('dive businesses come first, each group in the order given', () {
    final places = readOsmPlaces([
      _hit(category: 'amenity', type: 'bar', name: 'Bar 1'),
      _hit(name: 'Shop 1'),
      _hit(category: 'tourism', type: 'hotel', name: 'Hotel 2'),
      _hit(name: 'Shop 2'),
    ]);

    expect(places.map((p) => p.name), ['Shop 1', 'Shop 2', 'Bar 1', 'Hotel 2']);
  });

  test('an entry that is not a place is skipped, the rest are read', () {
    final places = readOsmPlaces([
      3,
      null,
      <String, Object?>{},
      {..._hit(name: 'Odd'), 'address': 'text', 'extratags': 7, 'lat': true},
      _hit(name: 'Good'),
    ]);

    expect(places.map((p) => p.name), ['Odd', 'Good']);
    expect(places.first.latitude, isNull);
    expect(places.first.longitude, isNull);
  });

  test('a place with no name of its own uses its display name', () {
    final place = _read({
      ..._hit(name: ''),
      'display_name': 'Shark Bay, Sharm, Egypt',
    });

    expect(place.name, 'Shark Bay');
  });
}
