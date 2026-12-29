import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_fields.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late DiveCenterRepository repository;

  setUp(() async {
    await setUpTestDatabase();
    repository = DiveCenterRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  DiveCenter createTestCenter({
    String id = '',
    String name = 'Test Dive Center',
    String? city,
    double? latitude,
    double? longitude,
    String? country,
    String? phone,
    String? email,
    String? website,
    List<String> affiliations = const [],
    double? rating,
    String notes = '',
  }) {
    final now = DateTime.now();
    return DiveCenter(
      id: id,
      name: name,
      city: city,
      latitude: latitude,
      longitude: longitude,
      country: country,
      phone: phone,
      email: email,
      website: website,
      affiliations: affiliations,
      rating: rating,
      notes: notes,
      createdAt: now,
      updatedAt: now,
    );
  }

  group('DiveCenterRepository', () {
    group('logo', () {
      final logo = Uint8List.fromList([1, 2, 3]);

      test('a created center keeps its logo', () async {
        final created = await repository.createDiveCenter(
          createTestCenter(name: 'Blue Reef').copyWith(logo: logo),
        );

        final read = await repository.getDiveCenterById(created.id);
        expect(read!.logo, [1, 2, 3]);
      });

      test('updating with logo null removes it', () async {
        final created = await repository.createDiveCenter(
          createTestCenter(name: 'Blue Reef').copyWith(logo: logo),
        );

        await repository.updateDiveCenter(created.copyWith(logo: null));

        final read = await repository.getDiveCenterById(created.id);
        expect(read!.logo, isNull);
      });

      test('the search results read the logo', () async {
        await repository.createDiveCenter(
          createTestCenter(name: 'Blue Reef').copyWith(logo: logo),
        );

        final found = await repository.searchDiveCenters('blue');
        expect(found.single.logo, [1, 2, 3]);
      });

      test('dives at one center share one logo instance', () async {
        final center = await repository.createDiveCenter(
          createTestCenter(name: 'Blue Reef').copyWith(logo: logo),
        );
        final dives = DiveRepository();
        final at = DateTime(2024, 1, 1, 10);
        await dives.createDive(Dive(id: '', dateTime: at, diveCenter: center));
        await dives.createDive(Dive(id: '', dateTime: at, diveCenter: center));

        final all = await dives.getAllDives();
        expect(all, hasLength(2));
        expect(all.first.diveCenter!.logo, [1, 2, 3]);
        // ProfileAvatar's image cache is keyed by the byte list's identity,
        // so one shared instance means one decode however many dives.
        expect(
          identical(all.first.diveCenter!.logo, all.last.diveCenter!.logo),
          isTrue,
        );
      });

      test('a single dive read carries its center logo', () async {
        final center = await repository.createDiveCenter(
          createTestCenter(name: 'Blue Reef').copyWith(logo: logo),
        );
        final dives = DiveRepository();
        final dive = await dives.createDive(
          Dive(id: '', dateTime: DateTime(2024, 1, 1), diveCenter: center),
        );

        final read = await dives.getDiveById(dive.id);
        expect(read!.diveCenter!.logo, [1, 2, 3]);
      });
    });

    group('stamp', () {
      const stamp =
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">'
          '<path d="M0 0L10 0L10 10Z" fill="#1a3a8a" fill-rule="evenodd"/>'
          '</svg>';

      test('a created center keeps its stamp', () async {
        final created = await repository.createDiveCenter(
          createTestCenter(name: 'Blue Reef').copyWith(stampSvg: stamp),
        );

        final read = await repository.getDiveCenterById(created.id);
        expect(read!.stampSvg, stamp);
      });

      test('updating with stampSvg null removes it', () async {
        final created = await repository.createDiveCenter(
          createTestCenter(name: 'Blue Reef').copyWith(stampSvg: stamp),
        );

        await repository.updateDiveCenter(created.copyWith(stampSvg: null));

        final read = await repository.getDiveCenterById(created.id);
        expect(read!.stampSvg, isNull);
      });

      test('the search results read the stamp', () async {
        await repository.createDiveCenter(
          createTestCenter(name: 'Blue Reef').copyWith(stampSvg: stamp),
        );

        final found = await repository.searchDiveCenters('blue');
        expect(found.single.stampSvg, stamp);
      });

      test('dive reads carry their center stamp', () async {
        final center = await repository.createDiveCenter(
          createTestCenter(name: 'Blue Reef').copyWith(stampSvg: stamp),
        );
        final dives = DiveRepository();
        final dive = await dives.createDive(
          Dive(id: '', dateTime: DateTime(2024, 1, 1), diveCenter: center),
        );

        expect((await dives.getAllDives()).single.diveCenter!.stampSvg, stamp);
        expect((await dives.getDiveById(dive.id))!.diveCenter!.stampSvg, stamp);
      });
    });

    group('createDiveCenter', () {
      test(
        'should create a new center with generated ID when ID is empty',
        () async {
          final center = createTestCenter(name: 'Ocean Adventures');

          final createdCenter = await repository.createDiveCenter(center);

          expect(createdCenter.id, isNotEmpty);
          expect(createdCenter.name, equals('Ocean Adventures'));
        },
      );

      test('should create a center with provided ID', () async {
        final center = createTestCenter(
          id: 'custom-center-id',
          name: 'Reef Divers',
        );

        final createdCenter = await repository.createDiveCenter(center);

        expect(createdCenter.id, equals('custom-center-id'));
      });

      test('should create a center with all fields', () async {
        final center = createTestCenter(
          name: 'Complete Dive Shop',
          city: 'Downtown Marina',
          latitude: 25.7617,
          longitude: -80.1918,
          country: 'USA',
          phone: '+1-305-555-0100',
          email: 'info@completedive.com',
          website: 'https://completedive.com',
          affiliations: ['PADI', 'SSI'],
          rating: 4.8,
          notes: 'Best shop in town',
        );

        final createdCenter = await repository.createDiveCenter(center);
        final fetchedCenter = await repository.getDiveCenterById(
          createdCenter.id,
        );

        expect(fetchedCenter, isNotNull);
        expect(fetchedCenter!.name, equals('Complete Dive Shop'));
        expect(fetchedCenter.city, equals('Downtown Marina'));
        expect(fetchedCenter.latitude, closeTo(25.7617, 0.0001));
        expect(fetchedCenter.longitude, closeTo(-80.1918, 0.0001));
        expect(fetchedCenter.country, equals('USA'));
        expect(fetchedCenter.phone, equals('+1-305-555-0100'));
        expect(fetchedCenter.email, equals('info@completedive.com'));
        expect(fetchedCenter.website, equals('https://completedive.com'));
        expect(fetchedCenter.affiliations, containsAll(['PADI', 'SSI']));
        expect(fetchedCenter.rating, equals(4.8));
        expect(fetchedCenter.notes, equals('Best shop in town'));
      });
    });

    group('getDiveCenterById', () {
      test('should return center when found', () async {
        final center = await repository.createDiveCenter(
          createTestCenter(name: 'Find Me Center'),
        );

        final result = await repository.getDiveCenterById(center.id);

        expect(result, isNotNull);
        expect(result!.name, equals('Find Me Center'));
      });

      test('should return null when center not found', () async {
        final result = await repository.getDiveCenterById('non-existent-id');

        expect(result, isNull);
      });
    });

    group('getDiveCentersByIds', () {
      test(
        'finds every id across chunks and passes over a missing one',
        () async {
          final ids = [
            for (final name in ['A', 'B', 'C'])
              (await repository.createDiveCenter(
                createTestCenter(name: name),
              )).id,
          ];

          final found = await repository.getDiveCentersByIds([
            ...ids,
            'non-existent-id',
          ]);

          expect(found.map((c) => c.name), unorderedEquals(['A', 'B', 'C']));
        },
      );

      test('asks nothing for no ids', () async {
        expect(await repository.getDiveCentersByIds(const []), isEmpty);
      });
    });

    group('getAllDiveCenters', () {
      test('should return empty list when no centers exist', () async {
        final result = await repository.getAllDiveCenters();

        expect(result, isEmpty);
      });

      test('should return all centers ordered by name', () async {
        await repository.createDiveCenter(
          createTestCenter(name: 'Zephyr Divers'),
        );
        await repository.createDiveCenter(
          createTestCenter(name: 'Aqua Adventures'),
        );
        await repository.createDiveCenter(
          createTestCenter(name: 'Marine Explorers'),
        );

        final result = await repository.getAllDiveCenters();

        expect(result.length, equals(3));
        expect(result[0].name, equals('Aqua Adventures'));
        expect(result[1].name, equals('Marine Explorers'));
        expect(result[2].name, equals('Zephyr Divers'));
      });
    });

    group('updateDiveCenter', () {
      test('should update center fields', () async {
        final center = await repository.createDiveCenter(
          createTestCenter(name: 'Original Center', city: 'Old Location'),
        );

        final updatedCenter = center.copyWith(
          name: 'Updated Center',
          city: 'New Location',
          rating: 5.0,
        );

        await repository.updateDiveCenter(updatedCenter);
        final result = await repository.getDiveCenterById(center.id);

        expect(result, isNotNull);
        expect(result!.name, equals('Updated Center'));
        expect(result.city, equals('New Location'));
        expect(result.rating, equals(5.0));
      });

      test('should update affiliations', () async {
        final center = await repository.createDiveCenter(
          createTestCenter(name: 'Affiliations Center', affiliations: ['PADI']),
        );

        final updatedCenter = center.copyWith(
          affiliations: ['PADI', 'SSI', 'NAUI'],
        );

        await repository.updateDiveCenter(updatedCenter);
        final result = await repository.getDiveCenterById(center.id);

        expect(result!.affiliations, containsAll(['PADI', 'SSI', 'NAUI']));
      });
    });

    // Issue #5660.
    test('a WhatsApp number is stored, found, changed and cleared', () async {
      final center = await repository.createDiveCenter(
        createTestCenter(name: 'Chat Center').copyWith(whatsapp: '+62 812'),
      );
      Future<DiveCenter> stored() async =>
          (await repository.getDiveCenterById(center.id))!;
      expect((await stored()).whatsapp, '+62 812');
      final found = await repository.searchDiveCenters('Chat');
      expect(found.single.whatsapp, '+62 812');

      await repository.updateDiveCenter(
        (await stored()).copyWith(whatsapp: '+62 813'),
      );
      expect((await stored()).whatsapp, '+62 813');

      final session = EditSession(await stored())
        ..set(diveCenterWhatsappField, null);
      await repository.updateDiveCenter(session.working);
      expect((await stored()).whatsapp, isNull);
    });

    test('a WhatsApp number comes with the center of a dive', () async {
      final center = await repository.createDiveCenter(
        createTestCenter(name: 'Chat Center').copyWith(whatsapp: '+62 812'),
      );
      final dives = DiveRepository();
      final dive = await dives.createDive(
        Dive(id: '', dateTime: DateTime(2026), diveCenter: center),
      );
      final listed = (await dives.getAllDives()).single;
      expect(listed.diveCenter!.whatsapp, '+62 812');
      final read = (await dives.getDiveById(dive.id))!;
      expect(read.diveCenter!.whatsapp, '+62 812');
    });

    // The number each agency gives a center (issue #5661).
    group('affiliation numbers', () {
      Future<DiveCenter> create() => repository.createDiveCenter(
        createTestCenter(
          name: 'Numbered Center',
          affiliations: ['SSI'],
        ).copyWith(affiliationNumbers: const {'SSI': '#810100', 'GUE': '7'}),
      );

      test('are saved clean, without one for an agency not chosen', () async {
        final center = await create();

        final result = await repository.getDiveCenterById(center.id);
        expect(result!.affiliationNumbers, {'SSI': '810100'});
      });

      test('come back from a search', () async {
        await create();

        final results = await repository.searchDiveCenters('Numbered');
        expect(results.single.affiliationNumbers, {'SSI': '810100'});
      });

      test('go with their affiliation', () async {
        final center = await create();

        await repository.updateDiveCenter(
          (await repository.getDiveCenterById(
            center.id,
          ))!.copyWith(affiliations: ['PADI']),
        );

        final result = await repository.getDiveCenterById(center.id);
        expect(result!.affiliationNumbers, isEmpty);
        final row = await DatabaseService.instance.database
            .customSelect('SELECT affiliation_numbers FROM dive_centers')
            .getSingle();
        expect(row.read<String?>('affiliation_numbers'), isNull);
      });
    });

    group('deleteDiveCenter', () {
      test('should delete existing center', () async {
        final center = await repository.createDiveCenter(
          createTestCenter(name: 'To Delete'),
        );

        await repository.deleteDiveCenter(center.id);
        final result = await repository.getDiveCenterById(center.id);

        expect(result, isNull);
      });

      test('should not throw when deleting non-existent center', () async {
        await expectLater(
          repository.deleteDiveCenter('non-existent-id'),
          completes,
        );
      });
    });

    group('searchDiveCenters', () {
      setUp(() async {
        await repository.createDiveCenter(
          createTestCenter(
            name: 'Ocean Blue Diving',
            city: 'Miami Beach',
            country: 'USA',
          ),
        );
        await repository.createDiveCenter(
          createTestCenter(
            name: 'Coral Reef Adventures',
            city: 'Key Largo',
            country: 'USA',
          ),
        );
        await repository.createDiveCenter(
          createTestCenter(
            name: 'Pacific Explorers',
            city: 'Sydney Harbor',
            country: 'Australia',
          ),
        );
      });

      test('should find centers by name', () async {
        final results = await repository.searchDiveCenters('Ocean');

        expect(results.length, equals(1));
        expect(results[0].name, equals('Ocean Blue Diving'));
      });

      test('should find centers by location', () async {
        final results = await repository.searchDiveCenters('Key Largo');

        expect(results.length, equals(1));
        expect(results[0].name, equals('Coral Reef Adventures'));
      });

      test('should find centers by country', () async {
        final results = await repository.searchDiveCenters('Australia');

        expect(results.length, equals(1));
        expect(results[0].name, equals('Pacific Explorers'));
      });

      test('should return empty list for no matches', () async {
        final results = await repository.searchDiveCenters('NonExistent');

        expect(results, isEmpty);
      });

      test('should be case insensitive', () async {
        final results = await repository.searchDiveCenters('CORAL');

        expect(results.length, equals(1));
        expect(results[0].name, equals('Coral Reef Adventures'));
      });
    });

    group('getDiveCentersByCountry', () {
      setUp(() async {
        await repository.createDiveCenter(
          createTestCenter(name: 'USA Center 1', country: 'USA'),
        );
        await repository.createDiveCenter(
          createTestCenter(name: 'USA Center 2', country: 'USA'),
        );
        await repository.createDiveCenter(
          createTestCenter(name: 'Australia Center', country: 'Australia'),
        );
      });

      test('should return centers for specified country', () async {
        final results = await repository.getDiveCentersByCountry('USA');

        expect(results.length, equals(2));
        expect(results.every((c) => c.country == 'USA'), isTrue);
      });

      test('should return empty list when no centers in country', () async {
        final results = await repository.getDiveCentersByCountry('Japan');

        expect(results, isEmpty);
      });
    });

    group('getDiveCentersWithCoordinates', () {
      setUp(() async {
        await repository.createDiveCenter(
          createTestCenter(
            name: 'With Coords',
            latitude: 25.0,
            longitude: -80.0,
          ),
        );
        await repository.createDiveCenter(
          createTestCenter(name: 'Without Coords'),
        );
      });

      test('should return only centers with coordinates', () async {
        final results = await repository.getDiveCentersWithCoordinates();

        expect(results.length, equals(1));
        expect(results[0].name, equals('With Coords'));
        expect(results[0].hasCoordinates, isTrue);
      });
    });

    group('getDiveCountsByCenter', () {
      test('should be empty when no dive names a center', () async {
        await repository.createDiveCenter(createTestCenter(name: 'New Center'));

        expect(await repository.getDiveCountsByCenter(), isEmpty);
      });

      test(
        'should count each center and leave out one with no dives',
        () async {
          final busy = await repository.createDiveCenter(
            createTestCenter(name: 'Busy'),
          );
          final other = await repository.createDiveCenter(
            createTestCenter(name: 'Other'),
          );
          await repository.createDiveCenter(createTestCenter(name: 'Quiet'));
          final dives = DiveRepository();
          final at = DateTime(2024, 1, 1, 10);
          await dives.createDive(Dive(id: '', dateTime: at, diveCenter: busy));
          await dives.createDive(Dive(id: '', dateTime: at, diveCenter: busy));
          await dives.createDive(Dive(id: '', dateTime: at, diveCenter: other));
          await dives.createDive(Dive(id: '', dateTime: at));

          expect(await repository.getDiveCountsByCenter(), {
            busy.id: 2,
            other.id: 1,
          });
        },
      );
    });

    group('getCountries', () {
      test('should return empty list when no centers exist', () async {
        final countries = await repository.getCountries();

        expect(countries, isEmpty);
      });

      test('should return unique countries ordered alphabetically', () async {
        await repository.createDiveCenter(
          createTestCenter(name: 'Center 1', country: 'USA'),
        );
        await repository.createDiveCenter(
          createTestCenter(name: 'Center 2', country: 'Australia'),
        );
        await repository.createDiveCenter(
          createTestCenter(
            name: 'Center 3',
            country: 'USA', // duplicate
          ),
        );
        await repository.createDiveCenter(
          createTestCenter(name: 'Center 4', country: 'Mexico'),
        );

        final countries = await repository.getCountries();

        expect(countries, equals(['Australia', 'Mexico', 'USA']));
      });

      test('should exclude null and empty countries', () async {
        await repository.createDiveCenter(
          createTestCenter(name: 'With Country', country: 'USA'),
        );
        await repository.createDiveCenter(
          createTestCenter(name: 'No Country', country: null),
        );

        final countries = await repository.getCountries();

        expect(countries, equals(['USA']));
      });
    });
  });

  group('opening hours (#4667)', () {
    final hours = OpeningHours(
      schedules: [
        OpeningSchedule(
          days: {
            DateTime.monday: DayHours.ranges(const [TimeRange(1020, 1200)]),
            DateTime.saturday: DayHours.ranges(const [
              TimeRange(600, 840),
              TimeRange(900, 1020),
            ]),
          },
        ),
      ],
      note: 'Trimix on Wednesdays',
    );

    test('round-trip through both mappers and clear', () async {
      final created = await repository.createDiveCenter(
        createTestCenter(name: 'Dive Friends').copyWith(openingHours: hours),
      );
      final byId = await repository.getDiveCenterById(created.id);
      expect(byId!.openingHours, hours);
      final found = await repository.searchDiveCenters('Dive Friends');
      expect(found.single.openingHours, hours);

      await repository.updateDiveCenter(byId.copyWith(openingHours: null));
      final cleared = await repository.getDiveCenterById(created.id);
      expect(cleared!.openingHours, isNull);
    });

    // An older app must not strip what a newer one wrote.
    test('hours from a newer version survive another edit', () async {
      const newer = '{"v":2,"alwaysOpen":true,"holidays":["12-25"]}';
      final created = await repository.createDiveCenter(
        createTestCenter(name: 'Dive Friends'),
      );
      final db = DatabaseService.instance.database;
      await db.customStatement(
        'UPDATE dive_centers SET opening_hours = ? WHERE id = ?',
        [newer, created.id],
      );
      final stored = await repository.getDiveCenterById(created.id);

      await repository.updateDiveCenter(stored!.copyWith(name: 'Renamed'));

      final row = await db
          .customSelect('SELECT name, opening_hours FROM dive_centers')
          .getSingle();
      expect(row.data, {'name': 'Renamed', 'opening_hours': newer});
    });
  });

  test('fill hours round-trip through both mappers and clear', () async {
    final created = await repository.createDiveCenter(
      createTestCenter(
        name: 'Dive Friends',
      ).copyWith(fillOpensAt: 480, fillClosesAt: 1020),
    );
    final byId = await repository.getDiveCenterById(created.id);
    expect(byId!.fillOpensAt, 480);
    expect(byId.fillClosesAt, 1020);
    final found = await repository.searchDiveCenters('Dive Friends');
    expect(found.single.fillClosesAt, 1020);

    await repository.updateDiveCenter(
      byId.copyWith(fillOpensAt: null, fillClosesAt: null),
    );
    final cleared = await repository.getDiveCenterById(created.id);
    expect(cleared!.fillOpensAt, isNull);
    expect(cleared.fillClosesAt, isNull);
  });

  test('isPermanentlyClosed round-trips (#3379)', () async {
    final created = await repository.createDiveCenter(
      createTestCenter(
        name: 'Toucan Diving',
      ).copyWith(isPermanentlyClosed: true),
    );

    final byId = await repository.getDiveCenterById(created.id);
    expect(byId!.isPermanentlyClosed, isTrue);
    final listed = await repository.getAllDiveCenters();
    expect(listed.single.isPermanentlyClosed, isTrue);

    await repository.updateDiveCenter(
      byId.copyWith(isPermanentlyClosed: false),
    );
    final reopened = await repository.getDiveCenterById(created.id);
    expect(reopened!.isPermanentlyClosed, isFalse);
  });
}
