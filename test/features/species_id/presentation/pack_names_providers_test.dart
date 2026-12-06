import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_store.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/domain/entities/pack_names.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/presentation/providers/pack_names_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

import '../domain/manifest_fixture.dart';
import 'species_id_fakes.dart';

class _Store extends SpeciesPackStore {
  _Store({this.pack, this.throws = false})
    : super(supportPath: () async => '/unused', engine: 'coreml');

  final InstalledPack? pack;
  final bool throws;

  @override
  Future<InstalledPack?> installed() async {
    if (throws) throw StateError('disk');
    return pack;
  }

  @override
  Future<PackNames> readNames(InstalledPack pack) async => const PackNames({
    2: {'de': 'Brauner Chromis'},
  });

  @override
  Future<List<PackCandidate>> readCandidates(InstalledPack pack) async => [
    parrotfish,
    chromis,
  ];
}

class _Species extends SpeciesRepository {
  _Species(this.rows);

  final List<Species> rows;
  final updated = <Species>[];

  @override
  Future<List<Species>> getAllSpecies({List<String>? ids}) async => rows;

  @override
  Future<void> updateSpecies(Species species) async => updated.add(species);
}

final _pack = InstalledPack(
  manifest: SpeciesPackManifest.parse(manifestJson((_) {})),
  directory: '/pack',
  detectorPaths: const ['/pack/d'],
  classifierPath: '/pack/c',
);

const _brownChromis = Species(
  id: 'own-2',
  commonName: 'Brown Chromis',
  scientificName: 'Chromis multilineata',
  category: SpeciesCategory.fish,
);

/// Existing pack species renamed at app start (issue #5448).
void main() {
  setUp(() {
    marineLifeIdEnabled = true;
    addTearDown(resetMarineLifeIdEnabled);
  });

  Future<_Species> runWith(_Store store, {String locale = 'de'}) async {
    final repo = _Species([_brownChromis]);
    final container = ProviderContainer(
      overrides: [
        speciesPackStoreProvider.overrideWithValue(store),
        speciesRepositoryProvider.overrideWithValue(repo),
        localeProvider.overrideWithValue(locale),
      ],
    );
    addTearDown(container.dispose);
    await renamePackSpeciesIn(container);
    return repo;
  }

  test('renames species still named in English', () async {
    final repo = await runWith(_Store(pack: _pack));
    expect(repo.updated.single.commonName, 'Brauner Chromis');
  });

  test('does nothing in English', () async {
    final repo = await runWith(_Store(pack: _pack), locale: 'en');
    expect(repo.updated, isEmpty);
  });

  test('does nothing without a pack', () async {
    final repo = await runWith(_Store());
    expect(repo.updated, isEmpty);
  });

  test('never throws', () async {
    final repo = await runWith(_Store(throws: true));
    expect(repo.updated, isEmpty);
  });
}
