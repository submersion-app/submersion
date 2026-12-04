import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../../helpers/test_database.dart';

/// The dive list's summary queries must carry the site's city and island so
/// the row's location reads like the full dive's (issue #5277): "St Malo ·
/// Bretagne, France", not "Bretagne, France".
void main() {
  late DiveRepository repository;
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveRepository();
  });
  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> insertDiveAtSite({
    required String id,
    String? city,
    String? island,
    String? region,
    String? country,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diveSites)
        .insert(
          DiveSitesCompanion(
            id: Value('site-$id'),
            name: const Value('Le Fort'),
            city: Value(city),
            island: Value(island),
            region: Value(region),
            country: Value(country),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: Value(id),
            diveDateTime: Value(now),
            siteId: Value('site-$id'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  test('paged summaries carry the city into siteLocation', () async {
    await insertDiveAtSite(
      id: 'malo',
      city: 'St Malo',
      region: 'Bretagne',
      country: 'France',
    );

    final summaries = await repository.getDiveSummaries(limit: 10);

    expect(summaries.single.siteCity, 'St Malo');
    expect(summaries.single.siteLocation, 'St Malo · Bretagne, France');
  });

  test('summaries by id carry the island when there is no city', () async {
    await insertDiveAtSite(id: 'gozo', island: 'Gozo', country: 'Malta');

    final summaries = await repository.getSummariesByIds(['gozo']);

    expect(summaries.single.siteIsland, 'Gozo');
    expect(summaries.single.siteLocation, 'Gozo · Malta');
  });

  // The row names the town, so a search for the town finds the dive.
  test('search finds a dive by its site city or island', () async {
    await insertDiveAtSite(id: 'malo', city: 'St Malo', country: 'France');
    await insertDiveAtSite(id: 'gozo', island: 'Gozo', country: 'Malta');

    final byCity = await repository.searchDiveSummaries('malo');
    final byIsland = await repository.searchDiveSummaries('gozo');

    expect(byCity.map((s) => s.id), ['malo']);
    expect(byIsland.map((s) => s.id), ['gozo']);
  });
}
