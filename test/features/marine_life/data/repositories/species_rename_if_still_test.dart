import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/test_database.dart';

/// A rename that only applies while the name is still the one it read
/// (issue #5448): nothing written meanwhile is overwritten.
void main() {
  late SpeciesRepository repo;

  setUp(() async {
    await setUpTestDatabase();
    repo = SpeciesRepository();
  });
  tearDown(() {
    applyGlobalTestDefaults();
    return tearDownTestDatabase();
  });

  Future<String> chromis() async => (await repo.createSpecies(
    commonName: 'Brown Chromis',
    scientificName: 'Chromis multilineata',
    category: SpeciesCategory.fish,
    description: 'From the reef',
  )).id;

  test('renames a species whose name is still the one expected', () async {
    final id = await chromis();

    final renamed = await repo.renameIfStill(
      id,
      from: 'Brown Chromis',
      to: 'Brauner Chromis',
    );

    expect(renamed, isTrue);
    final species = await repo.getSpeciesById(id);
    expect(species!.commonName, 'Brauner Chromis');
    expect(species.description, 'From the reef');
  });

  test('leaves a species renamed meanwhile, and all its fields', () async {
    final id = await chromis();
    final edited = (await repo.getSpeciesById(id))!.copyWith(
      commonName: 'My chromis',
      description: 'Edited on another device',
    );
    await repo.updateSpecies(edited);

    final renamed = await repo.renameIfStill(
      id,
      from: 'Brown Chromis',
      to: 'Brauner Chromis',
    );

    expect(renamed, isFalse);
    final species = await repo.getSpeciesById(id);
    expect(species!.commonName, 'My chromis');
    expect(species.description, 'Edited on another device');
  });

  test(
    'writes only the name, so another field edited meanwhile is kept',
    () async {
      final id = await chromis();
      await repo.updateSpecies(
        (await repo.getSpeciesById(id))!.copyWith(description: 'Synced in'),
      );

      await repo.renameIfStill(
        id,
        from: 'Brown Chromis',
        to: 'Brauner Chromis',
      );

      final species = await repo.getSpeciesById(id);
      expect(species!.commonName, 'Brauner Chromis');
      expect(species.description, 'Synced in');
    },
  );
}
