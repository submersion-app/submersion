import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/features/marine_life/data/services/custom_species_twins.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/data/services/species_seed_service.dart';
import 'package:submersion/features/marine_life/domain/entities/bundled_species_catalog.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart'
    as domain;

import '../../../helpers/in_memory_seed_version_store.dart';
import '../../../helpers/test_database.dart';

/// Issue #5692. species.is_group (v470) syncs like any other column. The
/// floor holds readers below 470, but their payloads still arrive here,
/// without the key.
void main() {
  const greenTurtle = domain.Species(
    id: 'sp_green_sea_turtle',
    commonName: 'Green Sea Turtle',
    scientificName: 'Chelonia mydas',
    category: SpeciesCategory.turtle,
    isBuiltIn: true,
  );
  const turtle = domain.Species(
    id: 'sp_group_turtle',
    commonName: 'Turtle',
    category: SpeciesCategory.turtle,
    isBuiltIn: true,
    isGroup: true,
  );
  const catalog = BundledSpeciesCatalog(
    version: 1,
    species: [greenTurtle, turtle],
  );

  late AppDatabase db;
  late SyncDataSerializer serializer;
  late SpeciesRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
    repository = SpeciesRepository();
    SpeciesSeedService.overrideCatalog(catalog);
    await repository.seedBuiltInSpecies(
      versionStore: InMemorySeedVersionStore(),
    );
  });
  tearDown(() async {
    SpeciesSeedService.clearCache();
    await tearDownTestDatabase();
  });

  Map<String, dynamic> peerRow(String id, {bool? isGroup}) => {
    'id': id,
    'commonName': 'Lobster from a peer',
    'scientificName': null,
    'category': 'invertebrate',
    'taxonomyClass': null,
    'description': null,
    'photoPath': null,
    'isBuiltIn': false,
    'hlc': '9999999999999:0:peer',
    'isGroup': ?isGroup,
  };

  Future<bool> storedFlag(String id) async =>
      (await repository.getSpeciesById(id))!.isGroup;

  test('a payload without the flag is a species when new here', () async {
    await serializer.upsertRecord('species', peerRow('c1'));
    expect(await storedFlag('c1'), isFalse);
  });

  test("a payload without the flag keeps this device's flag", () async {
    final mine = await repository.createSpecies(
      commonName: 'Lobster',
      category: SpeciesCategory.invertebrate,
      isGroup: true,
    );
    await serializer.upsertRecord('species', peerRow(mine.id));
    final after = (await repository.getSpeciesById(mine.id))!;
    expect(after.commonName, 'Lobster from a peer');
    expect(after.isGroup, isTrue);
  });

  test('a payload with the flag sets it', () async {
    await serializer.upsertRecord('species', peerRow('c1', isGroup: true));
    expect(await storedFlag('c1'), isTrue);
  });

  test('an edited built-in group exports its flag', () async {
    await repository.updateSpecies(turtle.copyWith(description: 'Any turtle'));
    final row = await serializer.fetchRecord('species', turtle.id);
    expect(row!['isGroup'], isTrue);
    expect(row['hlc'], isNotNull);
  });

  test('a group is never folded into a catalogue twin', () async {
    // Another build could sync a group that still has a scientific name.
    await db
        .into(db.species)
        .insert(
          const SpeciesCompanion(
            id: Value('c1'),
            commonName: Value('Turtles'),
            scientificName: Value('Chelonia mydas'),
            category: Value('turtle'),
            isGroup: Value(true),
          ),
        );
    await foldCustomSpeciesTwins(db, SyncRepository(), catalog: catalog);
    expect(await repository.getSpeciesById('c1'), isNotNull);
  });
}
