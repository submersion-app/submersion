import 'dart:async';
import 'dart:ui' show Locale;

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

/// A pack that arrives while a pass is reading the store: the first
/// read sees none and waits for [gate].
class _ArrivingStore extends _Store {
  final gate = Completer<void>();
  InstalledPack? arrived;

  @override
  Future<InstalledPack?> installed() async {
    installedReads++;
    final seen = arrived;
    if (installedReads == 1) await gate.future;
    return seen;
  }
}

/// Species kept as a rename leaves them, so a second pass sees the first's.
class _Species extends SpeciesRepository {
  _Species(this._rows);

  List<Species> _rows;
  final updated = <Species>[];

  @override
  Future<List<Species>> getAllSpecies({List<String>? ids}) async => _rows;

  @override
  Future<bool> renameIfStill(
    String id, {
    required String from,
    required String scientificName,
    required String to,
  }) async {
    final row = _rows.firstWhere((s) => s.id == id);
    if (row.commonName != from) return false;
    final renamed = row.copyWith(commonName: to);
    _rows = [for (final s in _rows) s.id == id ? renamed : s];
    updated.add(renamed);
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

  group('renames asked for during a pass', () {
    ProviderContainer containerFor(_Store store, _Species repo) {
      final container = ProviderContainer(
        overrides: [
          speciesPackStoreProvider.overrideWithValue(store),
          speciesRepositoryProvider.overrideWithValue(repo),
          settingsProvider.overrideWith(
            (ref) => MockSettingsNotifier(const AppSettings(locale: 'de')),
          ),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    // Review of #5448: one pass at a time, so no row is written twice, and
    // however many ask meanwhile, one more pass follows.
    test('run one more pass after it, never alongside', () async {
      final store = _Store(pack: _pack);
      final repo = _Species([_brownChromis]);
      final rename = containerFor(store, repo).read(packSpeciesRenameProvider);

      await Future.wait([rename(), rename(), rename()]);

      expect(store.installedReads, 2);
      expect(repo.updated, hasLength(1));
    });

    // Review of #5448: the launch's own call joins a pass the launch check
    // started with the names it brought, rather than queuing a second.
    test('a launch call joins one under way', () async {
      final store = _Store(pack: _pack);
      final repo = _Species([_brownChromis]);
      final rename = containerFor(store, repo).read(packSpeciesRenameProvider);

      await Future.wait([rename(), rename(join: true)]);

      expect(store.installedReads, 1);
    });

    // Review of #5448: names or a pack that arrive while a pass runs are
    // used by the pass after it, not left for the next launch.
    test('use a pack that arrived meanwhile', () async {
      final store = _ArrivingStore();
      final repo = _Species([_brownChromis]);
      final rename = containerFor(store, repo).read(packSpeciesRenameProvider);

      final first = rename();
      await pumpEventQueue();
      store.arrived = _pack;
      final second = rename();
      store.gate.complete();
      await Future.wait([first, second]);

      expect(repo.updated.single.commonName, 'Brauner Chromis');
    });
  });

  // Review of #5448: the name is stored in the language it is shown in,
  // which on System is resolved over every preferred language.
  group('the app\'s language', () {
    test('is the one chosen in settings', () {
      expect(
        l10nAsShown('de', preferred: const [Locale('fr')]).localeName,
        'de',
      );
    });

    test('on System is the first preferred one the app has', () {
      expect(
        l10nAsShown(
          'system',
          preferred: const [Locale('ko'), Locale('de', 'AT')],
        ).localeName,
        'de',
      );
    });

    test('on System skips a generic locale', () {
      expect(
        l10nAsShown(
          'system',
          preferred: const [Locale('C'), Locale('fr')],
        ).localeName,
        'fr',
      );
    });

    test('on System is English when the app has none of them', () {
      expect(
        l10nAsShown('system', preferred: const [Locale('ko')]).localeName,
        'en',
      );
      expect(l10nAsShown('system', preferred: const []).localeName, 'en');
    });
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
            ({bool join = false}) async =>
                steps.add(join ? 'rename, joining' : 'rename'),
          ),
        ],
      );
      addTearDown(container.dispose);
      await namePackSpeciesAtLaunch(container);
      return steps;
    }

    test('checks the pack, then renames', () async {
      expect(await launch(), ['check', 'rename, joining']);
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
