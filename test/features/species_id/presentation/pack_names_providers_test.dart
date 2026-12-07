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
import 'package:submersion/features/species_id/presentation/providers/species_pack_controller.dart';

import '../../../helpers/mock_providers.dart' show MockSettingsNotifier;
import '../domain/manifest_fixture.dart';
import 'species_id_fakes.dart';

class _Store extends SpeciesPackStore {
  _Store({this.pack, this.throws = false})
    : super(supportPath: () async => '/unused', engine: 'coreml');

  final InstalledPack? pack;
  final bool throws;
  var installedReads = 0;

  @override
  Future<InstalledPack?> installed() async {
    installedReads++;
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
  Future<bool> renameIfStill(
    String id, {
    required String from,
    required String to,
  }) async {
    final row = rows.firstWhere((s) => s.id == id);
    if (row.commonName != from) return false;
    updated.add(row.copyWith(commonName: to));
    return true;
  }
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

  // Review of #5448: one pass at a time, so no row is written twice.
  test('a rename asked for during another joins it', () async {
    final store = _Store(pack: _pack);
    final container = ProviderContainer(
      overrides: [
        speciesPackStoreProvider.overrideWithValue(store),
        speciesRepositoryProvider.overrideWithValue(_Species([_brownChromis])),
        settingsProvider.overrideWith(
          (ref) => MockSettingsNotifier(const AppSettings(locale: 'de')),
        ),
      ],
    );
    addTearDown(container.dispose);
    final rename = container.read(packSpeciesRenameProvider);

    await Future.wait([rename(), rename()]);

    expect(store.installedReads, 1);
  });

  // Review of #5448: the check comes first, so names it brings are used.
  group('at launch', () {
    Future<List<String>> launch() async {
      final steps = <String>[];
      final container = ProviderContainer(
        overrides: [
          speciesPackControllerProvider.overrideWith(
            () => _RecordingController(steps),
          ),
          packSpeciesRenameProvider.overrideWithValue(
            () async => steps.add('rename'),
          ),
        ],
      );
      addTearDown(container.dispose);
      await namePackSpeciesAtLaunch(container);
      return steps;
    }

    test('checks the pack, then renames', () async {
      expect(await launch(), ['check', 'rename']);
    });

    // A soft restart disposes the container while launch steps still run.
    test('never throws once its container is disposed', () async {
      final container = ProviderContainer();
      container.dispose();
      await expectLater(namePackSpeciesAtLaunch(container), completes);
    });

    test('does nothing while identification is off', () async {
      marineLifeIdEnabled = false;
      expect(await launch(), isEmpty);
    });
  });

  test('never throws', () async {
    final repo = await runWith(_Store(throws: true));
    expect(repo.updated, isEmpty);
  });
}

/// Records the background check among the launch steps.
class _RecordingController extends SpeciesPackController {
  _RecordingController(this.steps);

  final List<String> steps;

  @override
  Future<void> checkInBackground({DateTime Function()? now}) async =>
      steps.add('check');
}
