import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';

import '../../../../helpers/test_database.dart';

/// Issue #4850: countries in dive order, year by year.
void main() {
  late AppDatabase db;
  late InsightsRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = InsightsRepository();
  });
  tearDown(() async => tearDownTestDatabase());

  DiveSitesCompanion site(String id, String? country, [String? code]) =>
      DiveSitesCompanion(
        id: Value(id),
        name: Value(id),
        country: Value(country),
        countryCode: Value(code),
        createdAt: const Value(0),
        updatedAt: const Value(0),
      );

  DivesCompanion dive(
    String id,
    DateTime start,
    String? siteId, {
    DateTime? entry,
    int? number,
    String? diverId,
    bool excluded = false,
    bool planned = false,
    double? maxDepth,
  }) => DivesCompanion(
    id: Value(id),
    diveNumber: Value(number),
    diverId: Value(diverId),
    siteId: Value(siteId),
    // The wall clock flagged as UTC, the way dive_date_time stores it.
    diveDateTime: Value(start.millisecondsSinceEpoch),
    entryTime: Value(entry?.millisecondsSinceEpoch),
    maxDepth: Value(maxDepth),
    excludedFromStats: Value(excluded),
    isPlanned: Value(planned),
    createdAt: const Value(0),
    updatedAt: const Value(0),
  );

  Future<void> seed(
    List<DiveSitesCompanion> sites,
    List<DivesCompanion> dives,
  ) => db.batch((batch) {
    batch.insertAll(db.diveSites, sites);
    batch.insertAll(db.dives, dives);
  });

  final countries = [
    site('de', 'Germany', 'DE'),
    site('it', 'Italy', 'IT'),
    site('none', null),
  ];

  Future<Map<int, List<String?>>> codes({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async => {
    for (final year in await repository.getCountryCrossings(
      diverId: diverId,
      filter: filter,
    ))
      year.year: [for (final country in year.countries) country.code],
  };

  test('no dives give no years', () async {
    expect(await codes(), isEmpty);
  });

  test('reads dives in date order, not insert order', () async {
    await seed(countries, [
      dive('c', DateTime.utc(2025, 7), 'de'),
      dive('a', DateTime.utc(2024, 7), 'it'),
      dive('b', DateTime.utc(2025, 5), 'it'),
      dive('x', DateTime.utc(2025, 6), 'none'),
      dive('y', DateTime.utc(2025, 6, 2), null),
    ]);

    final result = await codes();

    expect(result, {
      2024: ['IT'],
      2025: ['IT', 'DE'],
    });
    expect(result.keys, [2024, 2025]);
  });

  test('a New Year\'s Eve night dive stays in its own year', () async {
    await seed(countries, [
      dive('late', DateTime.utc(2024, 12, 31, 23, 30), 'de'),
      dive('early', DateTime.utc(2025, 1, 1, 0, 30), 'de'),
    ]);

    expect(await codes(), {
      2024: ['DE'],
      2025: ['DE'],
    });
  });

  test('dives at the same time go by dive number', () async {
    final day = DateTime.utc(2025, 5, 6);
    await seed(countries, [
      dive('a', day, 'de', number: 3),
      dive('b', day, 'it', number: 1),
      dive('c', day, 'it', number: 2),
    ]);

    expect(await codes(), {
      2025: ['IT', 'DE'],
    });
  });

  test('a dive without a number ties with number 0, as in the list', () async {
    final day = DateTime.utc(2025, 5, 6);
    await seed(countries, [
      dive('a', day, 'de', number: 0),
      dive('b', day, 'it'),
    ]);

    expect(await codes(), {
      2025: ['DE', 'IT'],
    });
  });

  test('the entry time orders dives, as in the dive list', () async {
    await seed(countries, [
      dive(
        'a',
        DateTime.utc(2025, 5, 6, 14),
        'de',
        entry: DateTime.utc(2025, 5, 6, 9),
      ),
      dive('b', DateTime.utc(2025, 5, 6, 11), 'it'),
    ]);

    expect(await codes(), {
      2025: ['DE', 'IT'],
    });
  });

  test('a dive with an impossible date does not fail the card', () async {
    await seed(countries, [
      dive('a', DateTime.utc(2025, 5, 1), 'de'),
      dive('b', DateTime.utc(2025, 5, 2), 'it'),
    ]);
    // Microseconds where milliseconds belong: strftime gives no year.
    await db.customStatement(
      "UPDATE dives SET dive_date_time = 1746144000000000 WHERE id = 'b'",
    );

    expect(await codes(), {
      2025: ['DE'],
    });
  });

  test('planned and excluded dives do not count', () async {
    await seed(countries, [
      dive('a', DateTime.utc(2025, 5, 1), 'de'),
      dive('b', DateTime.utc(2025, 5, 2), 'it', excluded: true),
      dive('c', DateTime.utc(2025, 5, 3), 'it', planned: true),
    ]);

    expect(await codes(), {
      2025: ['DE'],
    });
  });

  test('follows the diver and the Insights filter', () async {
    for (final id in ['me', 'them']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion(
              id: Value(id),
              name: Value(id),
              createdAt: const Value(0),
              updatedAt: const Value(0),
            ),
          );
    }
    await seed(countries, [
      dive('a', DateTime.utc(2025, 5, 1), 'de', diverId: 'me', maxDepth: 30),
      dive('b', DateTime.utc(2025, 5, 2), 'it', diverId: 'me', maxDepth: 8),
      dive('c', DateTime.utc(2025, 5, 3), 'it', diverId: 'them', maxDepth: 30),
    ]);

    expect(await codes(diverId: 'me'), {
      2025: ['DE', 'IT'],
    });
    expect(
      await codes(diverId: 'me', filter: const DiveFilterState(minDepth: 18)),
      {
        2025: ['DE'],
      },
    );
  });

  test('15,000 dives read in one pass', () async {
    final start = DateTime.utc(1990);
    await seed(countries, [
      for (var i = 0; i < 15000; i++)
        dive(
          'd$i',
          start.add(Duration(hours: i * 20)),
          // A change of country every 100 dives.
          (i ~/ 100).isEven ? 'de' : 'it',
          number: i,
        ),
    ]);

    final years = await repository.getCountryCrossings();

    expect(years.length, greaterThan(30));
    final flags = years.fold(0, (sum, y) => sum + y.countries.length);
    // 150 runs, and at most one more flag for each year that starts mid-run.
    expect(flags, inInclusiveRange(150, 150 + years.length));
  });
}
