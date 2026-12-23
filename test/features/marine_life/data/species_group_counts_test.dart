import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/connections/data/repositories/connections_repository.dart';
import 'package:submersion/features/connections/domain/entities/connection_kind.dart';
import 'package:submersion/features/explore/data/explore_repository.dart';
import 'package:submersion/features/explore/domain/query_model.dart';
import 'package:submersion/features/insights/data/observation_inputs_loader.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/marine_life/data/repositories/seen_species_repository.dart';
import 'package:submersion/features/marine_life/data/repositories/species_map_repository.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';

import '../../../helpers/test_database.dart';

/// Issue #5692: a group ("Turtle") is what was seen, but it is not a
/// species, so nothing that counts or ranks species may count it. One
/// logbook and every count, so no two screens can disagree: dive 1 at site
/// a logs species x and group g, dive 2 at site b logs group g only.
void main() {
  late AppDatabase db;
  final insights = InsightsRepository();
  final at = DateTime.utc(2026, 6, 1, 9);

  Future<void> site(String id) => db
      .into(db.diveSites)
      .insert(
        DiveSitesCompanion.insert(
          id: id,
          name: 'Site $id',
          latitude: const Value(12),
          longitude: const Value(-68),
          createdAt: 0,
          updatedAt: 0,
        ),
      );
  Future<void> dive(String id, String siteId) => db
      .into(db.dives)
      .insert(
        DivesCompanion(
          id: Value(id),
          diveDateTime: Value(at.millisecondsSinceEpoch),
          siteId: Value(siteId),
          createdAt: const Value(0),
          updatedAt: const Value(0),
        ),
      );

  setUp(() async {
    db = await setUpTestDatabase();
    await site('a');
    await site('b');
    await dive('1', 'a');
    await dive('2', 'b');
    for (final (id, group) in [('x', false), ('g', true)]) {
      await db
          .into(db.species)
          .insert(
            SpeciesCompanion(
              id: Value(id),
              commonName: Value('Turtle $id'),
              category: const Value('turtle'),
              isGroup: Value(group),
            ),
          );
    }
    for (final (diveId, speciesId) in [('1', 'x'), ('1', 'g'), ('2', 'g')]) {
      await db
          .into(db.sightings)
          .insert(
            SightingsCompanion.insert(
              id: '$diveId$speciesId',
              diveId: diveId,
              speciesId: speciesId,
            ),
          );
    }
  });
  tearDown(tearDownTestDatabase);

  Future<void> setGroup(bool isGroup) async {
    final repository = SpeciesRepository();
    await repository.updateSpecies(
      (await repository.getSpeciesById('g'))!.copyWith(isGroup: isGroup),
    );
  }

  test('every count reads one species', () async {
    expect(await insights.getUniqueSpeciesCount(), 1);
    expect((await insights.getMostCommonSightings()).map((r) => r.id), ['x']);
    expect(
      (await insights.getBestSitesForMarineLife()).map((r) => (r.id, r.count)),
      [('a', 1)],
    );
    expect(await insights.getSpeciesFirstSeenSince(since: DateTime(2000)), 1);
    expect(
      (await insights.getRecentSpeciesSightings(
        recentDives: 10,
        limit: null,
      )).map((s) => s.id),
      ['x'],
    );
    expect(
      (await insights.getOutingDives()).expand((d) => d.speciesIds).toSet(),
      {'x'},
    );
    expect(await insights.getSiteMapSpecies(), {
      'a': {'x'},
    });
    expect(
      {
        for (final pin in await SpeciesMapRepository().getSitePins())
          pin.siteId: (pin.speciesCount, pin.groupCount),
      },
      {'a': (1, 1), 'b': (0, 1)},
      reason: 'a site with only a group keeps its pin',
    );
    expect(
      await ExploreRepository().diveCountsBySubject(
        ParsedSubject.species,
        null,
      ),
      {'x': 1},
    );
  });

  test('observations and connections know no group', () async {
    final inputs = await ObservationInputsLoader().load(
      diverId: null,
      now: DateTime.utc(2026, 7),
    );
    expect(inputs.species.map((s) => s.id), ['x']);

    final nodes = await ConnectionsRepository().searchEntities(
      'Turtle',
      diverId: null,
    );
    expect(
      [
        for (final n in nodes)
          if (n.ref.kind == ConnectionKind.species) n.ref.id,
      ],
      ['x'],
    );
  });

  test(
    'the life list still holds the group, for the pages that show it',
    () async {
      final seen = await SeenSpeciesRepository().getSeenSpecies();
      expect(
        {for (final s in seen) s.species.id: s.species.isGroup},
        {'x': false, 'g': true},
      );
    },
  );

  test('flipping the flag moves its past sightings', () async {
    await setGroup(false);
    expect(await insights.getUniqueSpeciesCount(), 2);
    await setGroup(true);
    expect(await insights.getUniqueSpeciesCount(), 1);
    await setGroup(false);
    expect(await insights.getUniqueSpeciesCount(), 2);
  });

  test('outings tick when an entry becomes a group', () async {
    final ticks = <void>[];
    final sub = insights.watchOutingChanges().listen(ticks.add);
    addTearDown(sub.cancel);

    await setGroup(false);
    await pumpEventQueue();
    await Future<void>.delayed(const Duration(seconds: 1));

    expect(ticks, isNotEmpty);
  });
}
