import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late SpeciesRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = SpeciesRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  test('finds a species by scientific name, case-insensitively', () async {
    final created = await repository.createSpecies(
      commonName: 'Whale Shark',
      scientificName: 'Rhincodon typus',
      category: SpeciesCategory.shark,
    );

    final found = await repository.findSpeciesByScientificName(
      'rhincodon TYPUS',
    );

    expect(found?.id, created.id);
  });

  test('returns null for an unknown or empty scientific name', () async {
    expect(await repository.findSpeciesByScientificName('Nomen nudum'), isNull);
    expect(await repository.findSpeciesByScientificName('  '), isNull);
  });

  group('groups (issue #5692)', () {
    Future<void> row(
      String id,
      String name, {
      String? scientificName,
      bool builtIn = false,
      bool group = false,
    }) => db
        .into(db.species)
        .insert(
          SpeciesCompanion(
            id: Value(id),
            commonName: Value(name),
            scientificName: Value(scientificName),
            category: const Value('turtle'),
            isBuiltIn: Value(builtIn),
            isGroup: Value(group),
          ),
        );

    test('namesakes read built-in species, own entries, then built-in '
        'groups', () async {
      await row('builtin-group', 'Turtle', builtIn: true, group: true);
      await row('own', 'Turtle');
      await row('builtin-species', 'Turtle', builtIn: true);

      final found = await repository.findSpeciesByCommonName('turtle');

      expect(found.map((s) => s.id), [
        'builtin-species',
        'own',
        'builtin-group',
      ]);
    });

    test('a scientific name never finds a group', () async {
      await row('g', 'Turtles', scientificName: 'Chelonia mydas', group: true);

      expect(
        await repository.findSpeciesByScientificName('Chelonia mydas'),
        isNull,
      );
    });

    test('getOrCreateGroup reuses a group of that name', () async {
      await row('own', 'Turtle');
      await row('builtin-group', 'Turtle', builtIn: true, group: true);

      final group = await repository.getOrCreateGroup(
        commonName: ' turtle ',
        category: SpeciesCategory.turtle,
      );

      expect(group.id, 'builtin-group');
    });

    test(
      'getOrCreateGroup makes a group beside a species of that name',
      () async {
        await row('own', 'Slipper lobster');

        final group = await repository.getOrCreateGroup(
          commonName: 'Slipper lobster',
          category: SpeciesCategory.invertebrate,
        );

        expect(group.id, isNot('own'));
        expect(group.isGroup, isTrue);
        expect(group.category, SpeciesCategory.invertebrate);
        expect((await repository.getSpeciesById('own'))!.isGroup, isFalse);
      },
    );

    test(
      'getOrCreateSpecies makes a species beside a group of that name',
      () async {
        await row('builtin-group', 'Turtle', builtIn: true, group: true);

        final species = await repository.getOrCreateSpecies(
          commonName: 'Turtle',
          category: SpeciesCategory.other,
        );

        expect(species.id, isNot('builtin-group'));
        expect((await repository.getSpeciesById(species.id))!.isGroup, isFalse);
        // The next time reuses it.
        final again = await repository.getOrCreateSpecies(
          commonName: 'turtle',
          category: SpeciesCategory.other,
        );
        expect(again.id, species.id);
      },
    );
  });
}
