import 'dart:async';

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

import '../../../helpers/mock_providers.dart' show MockSettingsNotifier;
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
  Future<Species?> getSpeciesById(String id) async =>
      rows.where((s) => s.id == id).firstOrNull;

  @override
  Future<void> updateSpecies(Species species) async => updated.add(species);
}

final _pack = InstalledPack(
  manifest: SpeciesPackManifest.parse(manifestJson((_) {})),
  directory: '/pack',
  detectorPaths: const ['/pack/d'],
  classifierPath: '/pack/c',
);

/// Settings still loading: the placeholder until [load] lands the diver's.
class _LoadingSettings extends MockSettingsNotifier {
  _LoadingSettings(String placeholder)
    : super(AppSettings(locale: placeholder));

  final _loaded = Completer<void>();

  void load(String locale) {
    state = state.copyWith(locale: locale);
    _loaded.complete();
  }

  void fail() => _loaded.completeError(StateError('read failed'));

  @override
  Future<void> get settingsLoaded => _loaded.future;
}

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
        settingsProvider.overrideWith(
          (ref) => MockSettingsNotifier(AppSettings(locale: locale)),
        ),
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

  // The placeholder's language is not the diver's (review of #5448): a
  // rename stored in it would never be undone.
  group('waits for the diver\'s settings', () {
    Future<(_Species, Future<void>)> start(_LoadingSettings settings) async {
      final repo = _Species([_brownChromis]);
      final container = ProviderContainer(
        overrides: [
          speciesPackStoreProvider.overrideWithValue(_Store(pack: _pack)),
          speciesRepositoryProvider.overrideWithValue(repo),
          settingsProvider.overrideWith((ref) => settings),
        ],
      );
      addTearDown(container.dispose);
      return (repo, renamePackSpeciesIn(container));
    }

    test('and renames in their language, not the placeholder\'s', () async {
      final settings = _LoadingSettings('de');
      final (repo, run) = await start(settings);
      await pumpEventQueue();
      expect(repo.updated, isEmpty);
      settings.load('en');
      await run;
      expect(repo.updated, isEmpty);
    });

    test('and renames once they are loaded', () async {
      final settings = _LoadingSettings('en');
      final (repo, run) = await start(settings);
      settings.load('de');
      await run;
      expect(repo.updated.single.commonName, 'Brauner Chromis');
    });

    test('and renames nothing when they fail to load', () async {
      final settings = _LoadingSettings('de');
      final (repo, run) = await start(settings);
      settings.fail();
      await run;
      expect(repo.updated, isEmpty);
    });
  });

  test('never throws', () async {
    final repo = await runWith(_Store(throws: true));
    expect(repo.updated, isEmpty);
  });
}
