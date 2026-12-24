import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/species_id/data/services/suggestion_acceptor.dart';

import '../../../helpers/test_database.dart';
import '../presentation/species_id_fakes.dart';

/// Answers from a fixed list; records what it creates.
class _Species extends SpeciesRepository {
  _Species(this.byId);

  final Map<String, Species> byId;
  final created = <Species>[];

  @override
  Future<Species?> getSpeciesById(String id) async => byId[id];

  @override
  Future<Species?> findSpeciesByScientificName(String scientificName) async {
    for (final s in [...byId.values, ...created]) {
      if (s.scientificName?.toLowerCase() == scientificName.toLowerCase()) {
        return s;
      }
    }
    return null;
  }

  @override
  Future<Species> createSpecies({
    String? id,
    required String commonName,
    String? scientificName,
    required SpeciesCategory category,
    String? taxonomyClass,
    String? description,
    bool isGroup = false,
  }) async {
    final s = Species(
      id: 'new-${created.length}',
      commonName: commonName,
      scientificName: scientificName,
      category: category,
    );
    created.add(s);
    return s;
  }
}

const _builtIn = Species(
  id: 'sp_queen_parrotfish',
  commonName: 'Queen Parrotfish',
  scientificName: 'Scarus vetula',
  category: SpeciesCategory.fish,
  isBuiltIn: true,
);

void main() {
  test('a catalogue candidate is its catalogue species', () async {
    final repo = _Species({'sp_queen_parrotfish': _builtIn});
    expect(
      await SuggestionAcceptor(species: repo).resolve(parrotfish),
      _builtIn,
    );
    expect(repo.created, isEmpty);
  });

  test(
    'a catalogue species that is gone falls back to the scientific name',
    () async {
      const renamedOwn = Species(
        id: 'own-7',
        commonName: 'My parrotfish',
        scientificName: 'Scarus vetula',
        category: SpeciesCategory.fish,
      );
      final repo = _Species({'own-7': renamedOwn});
      expect(
        await SuggestionAcceptor(species: repo).resolve(parrotfish),
        renamedOwn,
      );
      expect(repo.created, isEmpty);
    },
  );

  test('an unknown species is created from the candidate', () async {
    final repo = _Species({});
    final species = await SuggestionAcceptor(species: repo).resolve(chromis);
    expect(species.commonName, 'Brown Chromis');
    expect(species.scientificName, 'Chromis multilineata');
    expect(species.category, SpeciesCategory.fish);
    expect(repo.created, hasLength(1));
  });

  // Issue #5448: a new species takes the name for the app's language.
  group('the name a new species is created with', () {
    test('is the one the acceptor is given', () async {
      final repo = _Species({});
      final made = await SuggestionAcceptor(
        species: repo,
        nameFor: (c) async => 'Brauner Chromis',
      ).resolve(chromis);
      expect(made.commonName, 'Brauner Chromis');
      expect(made.scientificName, chromis.scientificName);
    });

    test('is the English name by default', () async {
      final repo = _Species({});
      final made = await SuggestionAcceptor(species: repo).resolve(chromis);
      expect(made.commonName, 'Brown Chromis');
    });

    // Review of #5448: nothing is awaited between the guard and the write.
    test('a logbook opened while the name is read stops the create', () async {
      final repo = _Species({});
      var current = true;
      final acceptor = SuggestionAcceptor(
        species: repo,
        nameFor: (c) async {
          current = false; // another logbook opens meanwhile
          return 'Brauner Chromis';
        },
      );
      await expectLater(
        acceptor.resolveWithOrigin(chromis, mayCreate: () => current),
        throwsStateError,
      );
      expect(repo.created, isEmpty);
    });

    // Review of #5448: nothing is awaited between looking for the species
    // and creating it, so one another accept made meanwhile is not made
    // twice.
    test('a species made while the name is read is not made again', () async {
      final repo = _Species({});
      final acceptor = SuggestionAcceptor(
        species: repo,
        nameFor: (c) async {
          // Another accept of the same suggestion finishes meanwhile.
          await repo.createSpecies(
            commonName: c.commonName,
            scientificName: c.scientificName,
            category: c.category,
          );
          return 'Brauner Chromis';
        },
      );
      final resolved = await acceptor.resolveWithOrigin(chromis);
      expect(resolved.created, isFalse);
      expect(repo.created, hasLength(1));
    });

    test('is not given to a species the logbook already has', () async {
      const own = Species(
        id: 'own-2',
        commonName: 'Brown Chromis',
        scientificName: 'Chromis multilineata',
        category: SpeciesCategory.fish,
      );
      final repo = _Species({'own-2': own});
      final found = await SuggestionAcceptor(
        species: repo,
        nameFor: (c) async => 'Brauner Chromis',
      ).resolve(chromis);
      expect(found, own);
      expect(repo.created, isEmpty);
    });
  });

  test('a suggestion never resolves to a group (issue #5692)', () async {
    final db = await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    // Another build could sync a group that still has a scientific name.
    await db.customStatement(
      'INSERT INTO species (id, common_name, scientific_name, category, '
      "is_group) VALUES ('g', 'Chromis', 'Chromis multilineata', 'fish', 1)",
    );

    final species = await SuggestionAcceptor(
      species: SpeciesRepository(),
    ).resolve(chromis);

    expect(species.id, isNot('g'));
    expect(species.isGroup, isFalse);
  });
}
