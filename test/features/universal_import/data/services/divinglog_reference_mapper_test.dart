import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_types/presentation/dive_type_display.dart';
import 'package:submersion/features/universal_import/data/csv/transforms/dive_type_mapper.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_raw_types.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_reference_mapper.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_site_keys.dart';
import 'package:submersion/features/universal_import/data/services/import_site_location.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

DivingLogLogbook logbook({
  Map<int, DivingLogRawBuddy> buddies = const {},
  Map<int, DivingLogRawPlace> places = const {},
  Map<int, String> cities = const {},
  Map<int, String> countries = const {},
  Map<int, DivingLogRawTrip> trips = const {},
  Map<int, DivingLogRawShop> shops = const {},
  Map<int, DivingLogRawDiveType> diveTypes = const {},
  List<DivingLogRawCertification> certifications = const [],
  List<DivingLogRawDive> dives = const [],
}) => DivingLogLogbook(
  dives: dives,
  capabilities: const DivingLogCapabilities(tables: {}, columns: {}),
  buddiesById: buddies,
  placesById: places,
  cityNamesById: cities,
  countryNamesById: countries,
  tripsById: trips,
  shopsById: shops,
  diveTypesById: diveTypes,
  certifications: certifications,
);

void main() {
  group('sites', () {
    test('builds a site with coordinates from the Place row', () {
      final book = logbook(
        places: {
          10: const DivingLogRawPlace(
            id: 10,
            countryId: 30,
            place: 'Salt Pier',
            latitude: 12.13,
            longitude: -68.28,
            maxDepthMeters: 24.0,
          ),
        },
        countries: {30: 'Bonaire'},
        cities: {20: 'Kralendijk'},
        dives: [
          const DivingLogRawDive(id: 1, placeId: 10, cityId: 20, countryId: 30),
        ],
      );
      final sites = DivingLogReferenceMapper.sites(book);
      final site = sites.values.single;
      expect(site['name'], 'Salt Pier');
      expect(site['country'], 'Bonaire');
      expect(site['region'], 'Kralendijk');
      expect(site['latitude'], closeTo(12.13, 1e-9));
      expect(site['longitude'], closeTo(-68.28, 1e-9));
      expect(site['maxDepth'], closeTo(24.0, 1e-9));
    });

    test('keys the site exactly as phase 1 did, so the two fold', () {
      final book = logbook(
        places: {10: const DivingLogRawPlace(id: 10, place: 'Salt Pier')},
        cities: {20: 'Kralendijk'},
        countries: {30: 'Bonaire'},
        dives: [
          const DivingLogRawDive(id: 1, placeId: 10, cityId: 20, countryId: 30),
        ],
      );
      expect(
        DivingLogReferenceMapper.sites(book).keys.single,
        'divinglog_site_bonaire|kralendijk|salt pier',
      );
    });
  });

  group('a Place with only coordinates', () {
    // Coordinates are never discarded for want of a name (#2232). The key
    // falls back to the shared coordinate name, as Shearwater's does
    // (#2210): keyed on text alone, the dive never reached the naming.
    test('keeps its position, named from its coordinates', () {
      final book = logbook(
        places: {
          10: const DivingLogRawPlace(
            id: 10,
            latitude: 12.13,
            longitude: -68.28,
          ),
        },
        dives: [const DivingLogRawDive(id: 1, placeId: 10)],
      );

      final sites = DivingLogReferenceMapper.sites(book);

      final site = sites.values.single;
      expect(
        site['name'],
        ImportSiteLocation.nameFromCoordinates(12.13, -68.28),
      );
      expect(site['latitude'], closeTo(12.13, 1e-9));
      expect(site['longitude'], closeTo(-68.28, 1e-9));
      expect(
        sites.keys.single,
        DivingLogSiteKeys(book).keyFor(book.dives.single),
        reason: 'the dive has to reference the key the site is stored under',
      );
    });

    test('with no usable coordinates either, is still dropped', () {
      // 0/0 is the stand-in logbooks write for "no GPS set".
      final book = logbook(
        places: {
          10: const DivingLogRawPlace(id: 10, latitude: 0, longitude: 0),
        },
        dives: [const DivingLogRawDive(id: 1, placeId: 10)],
      );

      expect(DivingLogReferenceMapper.sites(book), isEmpty);
      expect(DivingLogSiteKeys(book).keyFor(book.dives.single), isNull);
    });
  });

  group('site fallback', () {
    test('falls back per component when a referenced row is missing', () {
      // PlaceID points at a row the file does not have. Dropping the
      // component would key the site on country and city alone, which no
      // longer matches the phase 1 key and names the site wrongly.
      const book = DivingLogLogbook(
        dives: [
          DivingLogRawDive(
            id: 1,
            placeId: 999,
            cityId: 20,
            countryId: 30,
            place: 'Salt Pier',
            city: 'Kralendijk',
            country: 'Bonaire',
          ),
        ],
        capabilities: DivingLogCapabilities(tables: {}, columns: {}),
        cityNamesById: {20: 'Kralendijk'},
        countryNamesById: {30: 'Bonaire'},
      );
      expect(
        DivingLogReferenceMapper.sites(book).keys.single,
        'divinglog_site_bonaire|kralendijk|salt pier',
      );
      expect(
        DivingLogReferenceMapper.sites(book).values.single['name'],
        'Salt Pier',
      );
    });
  });

  group('country fallback', () {
    test('takes the country from the Place when the dive lacks one', () {
      // Place carries its own CountryID, so a dive whose CountryID is
      // absent still has a relational country available.
      final book = logbook(
        places: {
          10: const DivingLogRawPlace(id: 10, countryId: 30, place: 'Karpata'),
        },
        countries: const {30: 'Bonaire'},
        dives: [const DivingLogRawDive(id: 1, placeId: 10)],
      );
      final site = DivingLogReferenceMapper.sites(book).values.single;
      expect(site['country'], 'Bonaire');
      expect(
        DivingLogReferenceMapper.sites(book).keys.single,
        'divinglog_site_bonaire|karpata',
      );
    });

    test('takes the country and region text a DiveMate Place carries '
        '(#3110)', () {
      // DiveMate has no CountryID. Without the text the importer
      // reverse-geocodes the coordinates and can land in the wrong country.
      final book = logbook(
        places: {
          10: const DivingLogRawPlace(
            id: 10,
            country: 'Österreich',
            region: 'Oberösterreich',
            place: 'Attersee Ost',
            latitude: 47.85,
            longitude: 13.55,
          ),
        },
        dives: [const DivingLogRawDive(id: 1, placeId: 10)],
      );
      final site = DivingLogReferenceMapper.sites(book).values.single;
      expect(site['country'], 'Österreich');
      expect(site['region'], 'Oberösterreich');
    });

    test('a country id still wins over the Place text', () {
      final book = logbook(
        places: {
          10: const DivingLogRawPlace(
            id: 10,
            countryId: 30,
            country: 'Stale text',
            place: 'Karpata',
          ),
        },
        countries: const {30: 'Bonaire'},
        dives: [const DivingLogRawDive(id: 1, placeId: 10)],
      );
      final site = DivingLogReferenceMapper.sites(book).values.single;
      expect(site['country'], 'Bonaire');
    });
  });

  group('site enrichment', () {
    test('a later Place-backed dive fills what an earlier one lacked', () {
      // The first dive's PlaceID dangles, so it reaches the same key only
      // through the free-text fallback and carries no Place data. The
      // second dive's Place row has the coordinates. First-wins would
      // emit the site without them.
      final book = logbook(
        places: {
          10: const DivingLogRawPlace(
            id: 10,
            countryId: 30,
            place: 'Salt Pier',
            latitude: 12.13,
            longitude: -68.28,
            maxDepthMeters: 24.0,
          ),
        },
        countries: const {30: 'Bonaire'},
        dives: [
          const DivingLogRawDive(
            id: 1,
            placeId: 999,
            countryId: 30,
            place: 'Salt Pier',
          ),
          const DivingLogRawDive(id: 2, placeId: 10, countryId: 30),
        ],
      );
      final sites = DivingLogReferenceMapper.sites(book);
      expect(sites, hasLength(1));
      final site = sites.values.single;
      expect(site['latitude'], closeTo(12.13, 1e-9));
      expect(site['longitude'], closeTo(-68.28, 1e-9));
      expect(site['maxDepth'], closeTo(24.0, 1e-9));
    });
  });

  group('site detail (#2271)', () {
    Map<String, dynamic> siteFor(DivingLogRawPlace place) =>
        DivingLogReferenceMapper.sites(
          logbook(
            places: {place.id: place},
            dives: [DivingLogRawDive(id: 1, placeId: place.id)],
          ),
        ).values.single;

    test('carries the Place fields into their own site fields', () {
      final site = siteFor(
        const DivingLogRawPlace(
          id: 10,
          place: 'Salt Pier',
          waterName: 'Caribbean Sea',
          difficulty: 'Easy',
          rating: 4,
          water: 1,
          altitude: 'Sea Level',
          comments: 'pier dive',
        ),
      );
      expect(site['bodyOfWater'], 'Caribbean Sea');
      expect(site['waterType'], 'salt');
      expect(site['difficulty'], 'beginner');
      expect(site['rating'], 4.0);
      expect(site['altitude'], 0.0);
      // Mapped values are no longer repeated as description text.
      expect(site['description'], 'pier dive');
    });

    test('keeps a difficulty it cannot map in the description', () {
      final site = siteFor(
        const DivingLogRawPlace(id: 10, place: 'Reef', difficulty: 'Spicy'),
      );
      expect(site.containsKey('difficulty'), isFalse);
      expect(site['description'], 'Difficulty: Spicy');
    });

    test('omits fields the Place left unset', () {
      final site = siteFor(
        const DivingLogRawPlace(id: 10, place: 'Reef', rating: 0, water: 0),
      );
      for (final key in [
        'bodyOfWater',
        'waterType',
        'difficulty',
        'rating',
        'altitude',
        'description',
      ]) {
        expect(site.containsKey(key), isFalse, reason: key);
      }
    });
  });

  group('zero sentinels', () {
    test('omits a zero max depth rather than storing it as a depth', () {
      final book = logbook(
        places: {
          10: const DivingLogRawPlace(
            id: 10,
            place: 'Salt Pier',
            maxDepthMeters: 0,
          ),
        },
        dives: [const DivingLogRawDive(id: 1, placeId: 10)],
      );
      final site = DivingLogReferenceMapper.sites(book).values.single;
      expect(site.containsKey('maxDepth'), isFalse);
    });
  });

  group('buddies', () {
    test('joins the name parts and keeps contact details', () {
      final book = logbook(
        buddies: {
          1: const DivingLogRawBuddy(
            id: 1,
            firstName: 'Alice',
            lastName: 'Smith',
            email: 'a@x.test',
            phone: '123',
            comments: 'good buddy',
          ),
        },
      );
      final buddy = DivingLogReferenceMapper.buddies(book).values.single;
      expect(buddy['name'], 'Alice Smith');
      expect(buddy['uddfId'], 'Alice Smith');
      expect(buddy['email'], 'a@x.test');
      expect(buddy['phone'], '123');
      expect(buddy['notes'], 'good buddy');
    });

    test('reports two buddy rows that share a display name', () {
      // Buddies are keyed by name so free-text references fold onto them,
      // which makes two distinct people with one name a single record.
      // That merge is reported rather than done silently.
      final book = logbook(
        buddies: {
          1: const DivingLogRawBuddy(id: 1, firstName: 'Sam', lastName: 'Lee'),
          2: const DivingLogRawBuddy(id: 2, firstName: 'Sam', lastName: 'Lee'),
          3: const DivingLogRawBuddy(id: 3, firstName: 'Ana'),
        },
      );
      expect(DivingLogReferenceMapper.buddyNameCollisions(book), ['Sam Lee']);
    });

    test('skips a row with no name at all', () {
      final book = logbook(buddies: {1: const DivingLogRawBuddy(id: 1)});
      expect(DivingLogReferenceMapper.buddies(book), isEmpty);
    });
  });

  group('trips, centers, types, certifications', () {
    test('maps a trip with its dates', () {
      final book = logbook(
        trips: {
          50: DivingLogRawTrip(
            id: 50,
            name: 'Bonaire 2024',
            startDate: DateTime.utc(2024, 5, 30),
            endDate: DateTime.utc(2024, 6, 8),
            comments: 'shore week',
          ),
        },
      );
      final trip = DivingLogReferenceMapper.trips(book).values.single;
      expect(trip['name'], 'Bonaire 2024');
      expect(trip['startDate'], DateTime.utc(2024, 5, 30));
      expect(trip['endDate'], DateTime.utc(2024, 6, 8));
      expect(trip['notes'], 'shore week');
    });

    test('maps a shop to a dive center', () {
      final book = logbook(
        shops: {
          40: const DivingLogRawShop(
            id: 40,
            name: 'Dive Friends',
            shopType: 'Dive Center',
            city: 'Kralendijk',
            country: 'Bonaire',
            email: 'd@x.test',
            url: 'https://x.test',
          ),
        },
      );
      final center = DivingLogReferenceMapper.diveCenters(book).values.single;
      expect(center['name'], 'Dive Friends');
      expect(center['city'], 'Kralendijk');
      expect(center['country'], 'Bonaire');
      expect(center['email'], 'd@x.test');
      expect(center['website'], 'https://x.test');
    });

    test('folds same-name shops with no differing detail into one center '
        '(#5943)', () {
      // DiveMate writes a new Shop row each time a dive names a dive
      // center, so one center can fill many rows.
      final book = logbook(
        shops: {
          40: const DivingLogRawShop(id: 40, name: 'Dive Friends'),
          41: const DivingLogRawShop(id: 41, name: ' dive friends'),
          42: const DivingLogRawShop(id: 42, name: 'Buddy Dive'),
        },
      );
      final centers = DivingLogReferenceMapper.diveCenters(book);
      expect(centers.keys, hasLength(3));
      expect(centers.values.toSet(), hasLength(2));
      expect(centers['divinglog_shop_41']!['uddfId'], 'divinglog_shop_40');
      expect(centers['divinglog_shop_41']!['name'], 'Dive Friends');
    });

    test('keeps same-name shops whose details differ apart', () {
      final book = logbook(
        shops: {
          40: const DivingLogRawShop(
            id: 40,
            name: 'Dive Friends',
            city: 'Kralendijk',
          ),
          41: const DivingLogRawShop(
            id: 41,
            name: 'Dive Friends',
            city: 'Hamburg',
          ),
        },
      );
      final centers = DivingLogReferenceMapper.diveCenters(book);
      expect(centers.values.toSet(), hasLength(2));
    });

    test('maps dive types keyed by the shared slug', () {
      final book = logbook(
        diveTypes: {
          5: const DivingLogRawDiveType(
            id: 5,
            name: 'Live Aboard',
            sortOrder: 6,
          ),
        },
      );
      final types = DivingLogReferenceMapper.diveTypes(book);
      final slug = DiveTypeEntity.generateSlug('Live Aboard');
      // The importer matches dive types on this slug, and a dive references
      // it through `diveTypeIds`, so id, uddfId and the ref must all be it.
      expect(types.keys.single, slug);
      final type = types.values.single;
      expect(type['id'], slug);
      expect(type['uddfId'], slug);
      expect(type['name'], 'Live Aboard');
      expect(type['sortOrder'], 6);
      expect(type['isBuiltIn'], isFalse);
    });

    test('a built-in name in a script without a slug keeps its type '
        '(#6232)', () {
      final book = logbook(
        diveTypes: {
          1: const DivingLogRawDiveType(id: 1, name: '\u30ca\u30a4\u30c8'),
        },
        dives: [
          const DivingLogRawDive(id: 1, diveTypeIds: [1]),
        ],
      );
      final type = DivingLogReferenceMapper.diveTypes(book).values.single;
      expect(type['name'], '\u30ca\u30a4\u30c8');
      expect(DivingLogReferenceMapper.diveTypeIdsFor(book, book.dives.single), [
        type['id'],
      ]);
    });

    test('two-word names in such a script stay two types (#6232)', () {
      final l10n = lookupAppLocalizations(const Locale('ar'));
      final names = [
        builtInDiveTypeName(l10n, 'boat')!,
        builtInDiveTypeName(l10n, 'shore')!,
      ];
      expect(names, everyElement(contains(' ')));
      final book = logbook(
        diveTypes: {
          1: DivingLogRawDiveType(id: 1, name: names[0]),
          2: DivingLogRawDiveType(id: 2, name: names[1]),
          3: const DivingLogRawDiveType(id: 3, name: '! ?'),
        },
        dives: [
          const DivingLogRawDive(id: 1, diveTypeIds: [1, 2, 3]),
        ],
      );
      final types = DivingLogReferenceMapper.diveTypes(book);
      expect(types.values.map((t) => t['name']), names);
      final dive = book.dives.single;
      expect(
        DivingLogReferenceMapper.diveTypeIdsFor(book, dive),
        types.keys.toList(),
      );
      expect(DivingLogReferenceMapper.unresolvedDiveTypeCount(book, dive), 1);
    });

    test("the diver's own types in such a script stay apart (#6232)", () {
      const names = [
        '\u05e6\u05dc\u05d9\u05dc\u05ea \u05e6\u05d9\u05dc\u05d5\u05dd',
        '\u05e6\u05dc\u05d9\u05dc\u05ea \u05dc\u05d9\u05de\u05d5\u05d3',
        '\u05e7\u05d5\u05e8\u05e1 2',
        '\u05de\u05d1\u05d7\u05df 2',
        '\u05e7\u05d5\u05e8\u05e1 *',
        '\u05e7\u05d5\u05e8\u05e1 **',
        '\u05e7\u05d5\u05e8\u05e1 A',
        '\u05de\u05d1\u05d7\u05df A',
      ];
      final book = logbook(
        diveTypes: {
          for (final (i, name) in names.indexed)
            i: DivingLogRawDiveType(id: i, name: name),
        },
        dives: [
          const DivingLogRawDive(id: 1, diveTypeIds: [0, 1, 2, 3, 4, 5, 6, 7]),
        ],
      );
      final types = DivingLogReferenceMapper.diveTypes(book);
      expect(types.values.map((t) => t['name']), names);
      // As stored ids they survive a UDDF round trip.
      expect(types.keys.map(mapDiveType), types.keys);
      final dive = book.dives.single;
      expect(
        DivingLogReferenceMapper.diveTypeIdsFor(book, dive),
        types.keys.toList(),
      );
      expect(DivingLogReferenceMapper.unresolvedDiveTypeCount(book, dive), 0);
    });

    test('a name spelled with separate marks is the same type', () {
      final book = logbook(
        diveTypes: {
          1: const DivingLogRawDiveType(
            id: 1,
            name: '\u30db\u3099\u30fc\u30c8\u91e3\u308a',
          ),
          2: const DivingLogRawDiveType(
            id: 2,
            name: '\u30dc\u30fc\u30c8\u91e3\u308a',
          ),
        },
        dives: [
          const DivingLogRawDive(id: 1, diveTypeIds: [1, 2]),
        ],
      );
      final type = DivingLogReferenceMapper.diveTypes(book).values.single;
      expect(type['name'], '\u30dc\u30fc\u30c8\u91e3\u308a');
    });

    test('a Latin name spelled with separate accents is the same type', () {
      final book = logbook(
        diveTypes: {
          1: const DivingLogRawDiveType(id: 1, name: 'E\u0301preuve'),
          2: const DivingLogRawDiveType(id: 2, name: '\u00C9preuve'),
        },
      );
      final type = DivingLogReferenceMapper.diveTypes(book).values.single;
      expect(type['name'], '\u00C9preuve');
    });

    test('counts a dive type whose name yields no slug as unresolved', () {
      // generateSlug strips everything outside [a-z0-9 -], so a name can be
      // non-blank and still produce nothing. Both diveTypes and
      // diveTypeIdsFor skip it, so the counter must agree or the loss is
      // silent.
      final book = logbook(
        diveTypes: {9: const DivingLogRawDiveType(id: 9, name: '!!!')},
        dives: [
          const DivingLogRawDive(id: 1, diveTypeIds: [9]),
        ],
      );
      expect(DivingLogReferenceMapper.diveTypes(book), isEmpty);
      expect(
        DivingLogReferenceMapper.diveTypeIdsFor(book, book.dives.single),
        isEmpty,
      );
      expect(
        DivingLogReferenceMapper.unresolvedDiveTypeCount(
          book,
          book.dives.single,
        ),
        1,
      );
    });

    test('maps a certification with its agency and date', () {
      final book = logbook(
        certifications: [
          DivingLogRawCertification(
            id: 1,
            name: 'Rescue Diver',
            organisation: 'PADI',
            certDate: DateTime.utc(2023, 9, 8),
            number: '12345',
            instructor: 'Jane Doe',
          ),
        ],
      );
      final cert = DivingLogReferenceMapper.certifications(book).values.single;
      expect(cert['name'], 'Rescue Diver');
      expect(cert['agency'], 'PADI');
      expect(cert['issueDate'], DateTime.utc(2023, 9, 8));
      expect(cert['cardNumber'], '12345');
      expect(cert['instructorName'], 'Jane Doe');
    });
  });
}
