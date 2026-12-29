import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_series_repository.dart';
import 'package:submersion/features/dive_log/data/services/dive_timeline_rezero.dart';

import '../../../../helpers/test_database.dart';

/// A promotion (Split, Remove source) makes the promoted source's start the
/// dive's zero, and everything the diver placed on the timeline moves with
/// the samples: a timed sighting (issue #5092) and a Dive Lab scenario's
/// branch point are read against the profile's time axis.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'd1',
            diveDateTime: 0,
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await db
        .into(db.species)
        .insert(
          const SpeciesCompanion(
            id: Value('turtle'),
            commonName: Value('Turtle'),
            category: Value('reptile'),
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  Future<void> sighting(String id, int? seenAt) => db
      .into(db.sightings)
      .insert(
        SightingsCompanion.insert(
          id: id,
          diveId: 'd1',
          speciesId: 'turtle',
        ).copyWith(seenAtSeconds: Value(seenAt)),
      );

  Future<void> scenario(String id, int branch) => db
      .into(db.diveScenarios)
      .insert(
        DiveScenariosCompanion.insert(
          id: id,
          diveId: 'd1',
          name: 'Lost deco gas',
          branchSeconds: branch,
          interventionsJson: '{}',
          createdAt: 0,
          updatedAt: 0,
        ),
      );

  Future<void> rezero(int offset) => rezeroDiveTimeline(
    db: db,
    sync: SyncRepository(database: db),
    profileSeries: ProfileSeriesRepository(),
    tankSeries: TankPressureSeriesRepository(),
    diveId: 'd1',
    offset: offset,
    now: 1000,
  );

  test('a timed sighting moves with the samples, never before the start, '
      'and an untimed one stays untimed', () async {
    await sighting('late', 600);
    await sighting('early', 60);
    await sighting('untimed', null);

    await rezero(120);

    final times = {
      for (final s in await db.select(db.sightings).get())
        s.id: s.seenAtSeconds,
    };
    expect(times, {'late': 480, 'early': 0, 'untimed': null});
  });

  test('a scenario\'s branch point moves with the samples, never before the '
      'start', () async {
    await scenario('deco', 900);
    await scenario('descent', 30);

    await rezero(120);

    final branches = {
      for (final s in await db.select(db.diveScenarios).get())
        s.id: s.branchSeconds,
    };
    expect(branches, {'deco': 780, 'descent': 0});
  });
}
