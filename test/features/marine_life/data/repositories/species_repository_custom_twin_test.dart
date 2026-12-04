import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/data/services/species_seed_service.dart';
import 'package:submersion/features/marine_life/domain/entities/bundled_species_catalog.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart'
    as domain;

import '../../../../helpers/in_memory_seed_version_store.dart';
import '../../../../helpers/test_database.dart';

domain.Species _row(String id, String name, String scientificName) =>
    domain.Species(
      id: id,
      commonName: name,
      scientificName: scientificName,
      category: SpeciesCategory.fish,
      description: '$name description',
      isBuiltIn: true,
    );

final _manta = _row('sp_manta', 'Manta', 'Mobula birostris');

/// Version 1 lacks the scorpionfish a diver then logs as a custom species;
/// version 2 adds it as a built-in row (issue #5274).
final _v1 = BundledSpeciesCatalog(version: 1, species: [_manta]);
final _v2 = BundledSpeciesCatalog(
  version: 2,
  species: [
    _manta,
    _row('sp_red_scorpionfish', 'Red Scorpionfish', 'Scorpaena scrofa'),
  ],
);

void main() {
  late AppDatabase db;
  late SpeciesRepository repository;
  late InMemorySeedVersionStore store;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = SpeciesRepository();
    store = InMemorySeedVersionStore();
    SpeciesSeedService.overrideCatalog(_v1);
    await repository.seedBuiltInSpecies(versionStore: store);
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('d1'),
            diveDateTime: Value(now),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  });

  tearDown(() async {
    SpeciesSeedService.clearCache();
    await tearDownTestDatabase();
  });

  Future<Specy?> read(String id) =>
      (db.select(db.species)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<List<String>> deletions(String entityType) async {
    final rows = await db
        .customSelect(
          'SELECT record_id FROM deletion_log WHERE entity_type = ?',
          variables: [Variable.withString(entityType)],
        )
        .get();
    return rows.map((r) => r.data['record_id'] as String).toList();
  }

  Future<void> upgrade() async {
    SpeciesSeedService.overrideCatalog(_v2);
    await repository.seedBuiltInSpecies(versionStore: store);
  }

  test('the upgrade folds a custom species into the built-in row with its '
      'scientific name', () async {
    final custom = await repository.createSpecies(
      commonName: 'Drachenkopf',
      scientificName: ' Scorpaena Scrofa ',
      category: SpeciesCategory.fish,
    );
    await repository.addSighting(diveId: 'd1', speciesId: custom.id);

    await upgrade();

    expect(await read(custom.id), isNull);
    final sightings = await db.select(db.sightings).get();
    expect(sightings.map((s) => s.speciesId), ['sp_red_scorpionfish']);
    // The custom row synced to the diver's other devices, so its removal
    // is published there too.
    expect(await deletions('species'), [custom.id]);
    expect(store.version, 2);
  });

  test('a custom species with another scientific name stays', () async {
    final custom = await repository.createSpecies(
      commonName: 'Rockfish',
      scientificName: 'Scorpaena porcus',
      category: SpeciesCategory.fish,
    );

    await upgrade();

    expect(await read(custom.id), isNotNull);
    expect(await deletions('species'), isEmpty);
  });

  test('a custom species without a scientific name stays', () async {
    final custom = await repository.createSpecies(
      commonName: 'Red Scorpionfish',
      category: SpeciesCategory.fish,
    );

    await upgrade();

    expect(await read(custom.id), isNotNull);
  });

  test('a launch without a catalog upgrade folds nothing', () async {
    SpeciesSeedService.overrideCatalog(_v2);
    await repository.seedBuiltInSpecies(versionStore: store);
    final custom = await repository.createSpecies(
      commonName: 'Drachenkopf',
      scientificName: 'Scorpaena scrofa',
      category: SpeciesCategory.fish,
    );

    await repository.seedBuiltInSpecies(versionStore: store);

    expect(await read(custom.id), isNotNull);
  });
}
