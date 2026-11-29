import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/domain/entities/sighting_abundance.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/core/utils/log_failure.dart';

/// Repository provider
final speciesRepositoryProvider = Provider<SpeciesRepository>((ref) {
  return SpeciesRepository();
});

/// All species provider
final allSpeciesProvider = FutureProvider<List<Species>>(readAllSpecies);

/// The body of [allSpeciesProvider], also read by the Identify viewer's scope
/// (issue #5122), where it reads that session's stores.
Future<List<Species>> readAllSpecies(Ref ref) async {
  final repository = ref.watch(speciesRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchSpeciesChanges());
  return repository.getAllSpecies();
}

/// Sighting counts per species, so a list can tell which species the
/// repository will refuse to delete without running one query per row.
final speciesSightingCountsProvider = FutureProvider<Map<String, int>>((
  ref,
) async {
  final repository = ref.watch(speciesRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchSightingChanges());
  return repository.sightingCountsBySpecies();
});

/// Species by category provider
final speciesByCategoryProvider =
    FutureProvider.family<List<Species>, SpeciesCategory>(
      readSpeciesByCategory,
    );

/// The body of [speciesByCategoryProvider], also read by the Identify
/// viewer's scope (issue #5122), where it reads that session's stores.
Future<List<Species>> readSpeciesByCategory(
  Ref ref,
  SpeciesCategory category,
) async {
  final repository = ref.watch(speciesRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchSpeciesChanges());
  return repository.getSpeciesByCategory(category);
}

/// Species search provider
final speciesSearchProvider = FutureProvider.family<List<Species>, String>(
  readSpeciesSearch,
);

/// The body of [speciesSearchProvider], also read by the Identify viewer's
/// scope (issue #5122), where it reads that session's stores.
Future<List<Species>> readSpeciesSearch(Ref ref, String query) async {
  if (query.isEmpty) {
    return ref.watch(allSpeciesProvider).value ?? [];
  }
  final repository = ref.watch(speciesRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchSpeciesChanges());
  return repository.searchSpecies(query);
}

/// Single species provider
final speciesProvider = FutureProvider.family<Species?, String>(readSpecies);

/// The body of [speciesProvider], also read by the Identify viewer's scope
/// (issue #5122), where it reads that session's stores.
Future<Species?> readSpecies(Ref ref, String id) async {
  final repository = ref.watch(speciesRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchSpeciesChanges());
  return repository.getSpeciesById(id);
}

/// Sightings for a dive provider
final diveSightingsProvider = FutureProvider.family<List<Sighting>, String>((
  ref,
  diveId,
) async {
  final repository = ref.watch(speciesRepositoryProvider);
  ref.invalidateSelfWhen(
    ref.watch(diveRepositoryProvider).watchDiveDetailChanges(),
  );
  return repository.getSightingsForDive(diveId);
});

/// Sightings notifier for managing sightings on a dive
class SightingsNotifier extends StateNotifier<List<Sighting>> {
  final SpeciesRepository _repository;
  final String? _diveId;

  SightingsNotifier(this._repository, this._diveId) : super([]) {
    if (_diveId != null) {
      logFailure(_loadSightings(), SightingsNotifier, 'load sightings');
    }
  }

  Future<void> _loadSightings() async {
    if (_diveId == null) return;
    final sightings = await _repository.getSightingsForDive(_diveId);
    state = sightings;
  }

  Future<void> addSighting({
    required String speciesId,
    required String speciesName,
    SpeciesCategory? speciesCategory,
    SightingAbundance abundance = SightingAbundance.seen,
    int count = 1,
    String notes = '',
  }) async {
    if (_diveId == null) {
      // For new dives, just add to local state
      final tempId = DateTime.now().millisecondsSinceEpoch.toString();
      final sighting = Sighting(
        id: tempId,
        diveId: '',
        speciesId: speciesId,
        speciesName: speciesName,
        speciesCategory: speciesCategory,
        abundance: abundance,
        count: count,
        notes: notes,
      );
      state = [...state, sighting];
    } else {
      // For existing dives, save to database
      final sighting = await _repository.addSighting(
        diveId: _diveId,
        speciesId: speciesId,
        abundance: abundance,
        count: count,
        notes: notes,
      );
      state = [...state, sighting];
    }
  }

  Future<void> updateSighting(Sighting sighting) async {
    if (_diveId != null) {
      await _repository.updateSighting(sighting);
    }
    state = state.map((s) => s.id == sighting.id ? sighting : s).toList();
  }

  Future<void> removeSighting(String id) async {
    if (_diveId != null) {
      await _repository.deleteSighting(id);
    }
    state = state.where((s) => s.id != id).toList();
  }

  void setSightings(List<Sighting> sightings) {
    state = sightings;
  }

  /// Save all sightings for a new dive
  Future<void> saveForDive(String diveId) async {
    for (final sighting in state) {
      await _repository.addSighting(
        diveId: diveId,
        speciesId: sighting.speciesId,
        abundance: sighting.abundance,
        count: sighting.count,
        notes: sighting.notes,
        seenAtSeconds: sighting.seenAtSeconds,
      );
    }
  }
}

/// Sightings notifier provider (for editing)
final sightingsNotifierProvider =
    StateNotifierProvider.family<SightingsNotifier, List<Sighting>, String?>((
      ref,
      diveId,
    ) {
      final repository = ref.watch(speciesRepositoryProvider);
      return SightingsNotifier(repository, diveId);
    });

/// Initialize species database with built-in species from bundled JSON asset
// no-tick: a one-shot seeding ACTION, not a cached read. It returns void, so
// there is no stale value to render, and ticking it on the species table would
// make the seed re-run every time it wrote a row.
final seedSpeciesProvider = FutureProvider<void>((ref) async {
  final repository = ref.watch(speciesRepositoryProvider);
  await repository.seedBuiltInSpecies();
});

// ===========================================================================
// Species Management (CRUD)
// ===========================================================================

/// Species list notifier for the species management page
class SpeciesListNotifier extends StateNotifier<AsyncValue<List<Species>>> {
  final SpeciesRepository _repository;
  final Ref _ref;

  SpeciesListNotifier(this._repository, this._ref)
    : super(const AsyncValue.loading()) {
    _loadSpecies();

    // Reload when the `species` table changes (e.g. a sync writes rows
    // directly), not just on local mutations. _loadSpecies() updates in place
    // without a loading flash, so it doubles as the silent reload.
    //
    // The same tick refreshes allSpeciesProvider, speciesByCategoryProvider
    // and speciesSearchProvider through their own invalidateSelfWhen, so the
    // mutations below invalidate nothing by hand. A manual invalidate here
    // would touch this Ref after an await, which throws once this autoDispose
    // provider has been disposed mid-write.
    final tableChangeSub = _repository.watchSpeciesChanges().listen(
      (_) => _loadSpecies(),
    );
    _ref.onDispose(tableChangeSub.cancel);
  }

  Future<void> _loadSpecies() async {
    try {
      final species = await _repository.getAllSpecies();
      if (mounted) state = AsyncValue.data(species);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  Future<Species> addSpecies({
    required String commonName,
    String? scientificName,
    required SpeciesCategory category,
    String? taxonomyClass,
    String? description,
  }) async {
    final species = await _repository.createSpecies(
      commonName: commonName,
      scientificName: scientificName,
      category: category,
      taxonomyClass: taxonomyClass,
      description: description,
    );
    await _loadSpecies();
    return species;
  }

  Future<void> updateSpecies(Species species) async {
    await _repository.updateSpecies(species);
    await _loadSpecies();
  }

  Future<void> deleteSpecies(String id) async {
    await _repository.deleteSpecies(id);
    await _loadSpecies();
  }

  Future<bool> isSpeciesInUse(String id) async {
    return _repository.isSpeciesInUse(id);
  }

  Future<void> resetBuiltInSpecies() async {
    await _repository.resetBuiltInSpecies();
    await _loadSpecies();
  }
}

/// Species list notifier provider for managing species
final speciesListNotifierProvider =
    StateNotifierProvider.autoDispose<
      SpeciesListNotifier,
      AsyncValue<List<Species>>
    >((ref) {
      final repository = ref.watch(speciesRepositoryProvider);
      return SpeciesListNotifier(repository, ref);
    });

// ===========================================================================
// Site Marine Life Providers (for Common Marine Life feature)
// ===========================================================================

/// Species spotted at a site (derived from dive sightings)
final siteSpottedSpeciesProvider =
    FutureProvider.family<List<SiteSpeciesSummary>, String>((
      ref,
      siteId,
    ) async {
      final repository = ref.watch(speciesRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchSpeciesChanges());
      // Derived from dive sightings, so it also goes stale when a dive is
      // merged away or a sync applies remote sightings -- neither of which
      // writes the species table.
      ref.invalidateSelfWhen(
        ref.read(diveRepositoryProvider).watchDiveDetailChanges(),
      );
      return repository.getSpeciesSpottedAtSite(siteId);
    });

/// Expected species at a site (manually curated)
final siteExpectedSpeciesProvider =
    FutureProvider.family<List<SiteSpeciesEntry>, String>((ref, siteId) async {
      final repository = ref.watch(speciesRepositoryProvider);
      // Reads site_species JOIN species, so it goes stale on a write to
      // either. Curating the list only ever touches site_species, so watching
      // species alone left the list unchanged after an add.
      ref.invalidateSelfWhen(repository.watchSiteSpeciesChanges());
      ref.invalidateSelfWhen(repository.watchSpeciesChanges());
      return repository.getExpectedSpeciesForSite(siteId);
    });

/// What the dive editor suggests for a site (issue #4383): the species other
/// dives there logged, with [excludeDiveId]'s own sightings left out, and the
/// site's expected list. Merged and ordered by `buildSiteSpeciesSuggestions`,
/// which needs the diver's language for alphabetical order.
///
/// Every logged dive counts, including one kept out of the statistics: it
/// still saw what it logged.
final siteSpeciesSuggestionSourcesProvider = FutureProvider.autoDispose
    .family<
      ({List<SiteSpeciesSummary> spotted, List<SiteSpeciesEntry> expected}),
      ({String siteId, String? excludeDiveId})
    >((ref, key) async {
      final repository = ref.watch(speciesRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchSpeciesChanges());
      // Sightings are dive detail: a merge or a sync that applies remote
      // sightings writes them without touching the species table.
      ref.invalidateSelfWhen(
        ref.read(diveRepositoryProvider).watchDiveDetailChanges(),
      );
      // The expected list keeps its own refresh rules (#1156); reuse them.
      final expectedFuture = ref.watch(
        siteExpectedSpeciesProvider(key.siteId).future,
      );
      final (spotted, expected) = await (
        repository.getSpeciesSpottedAtSite(
          key.siteId,
          excludeDiveId: key.excludeDiveId,
          statsScope: false,
        ),
        expectedFuture,
      ).wait;
      return (spotted: spotted, expected: expected);
    });

/// Notifier for managing expected species at a site
class SiteExpectedSpeciesNotifier
    extends StateNotifier<List<SiteSpeciesEntry>> {
  final SpeciesRepository _repository;
  final String _siteId;

  /// The active profile, whose role on a shared library site decides what
  /// it may change there (issue #2567).
  final Future<String?> Function() _actingDiverId;

  SiteExpectedSpeciesNotifier(
    this._repository,
    this._siteId, {
    Future<String?> Function()? actingDiverId,
  }) : _actingDiverId = actingDiverId ?? (() async => null),
       super([]) {
    logFailure(
      _loadExpectedSpecies(),
      SiteExpectedSpeciesNotifier,
      'load expected species',
    );
  }

  Future<void> _loadExpectedSpecies() async {
    final entries = await _repository.getExpectedSpeciesForSite(_siteId);
    state = entries;
  }

  /// Species with an insert in flight. `site_species` has no uniqueness
  /// constraint, and `state` only gains the entry once the write returns, so
  /// two calls that start together would both find the species absent.
  /// Claiming the id here is what makes the check hold: nothing else runs
  /// between reading `state` and adding to this set.
  final Set<String> _adding = {};

  Future<void> addSpecies(String speciesId) async {
    if (state.any((e) => e.speciesId == speciesId)) return;
    if (!_adding.add(speciesId)) return;
    try {
      final entry = await _repository.addExpectedSpecies(
        siteId: _siteId,
        speciesId: speciesId,
        actingDiverId: await _actingDiverId(),
      );
      state = [...state, entry];
    } finally {
      _adding.remove(speciesId);
    }
  }

  Future<void> removeSpecies(String speciesId) async {
    await _repository.removeExpectedSpecies(
      _siteId,
      speciesId,
      actingDiverId: await _actingDiverId(),
    );
    state = state.where((e) => e.speciesId != speciesId).toList();
  }

  Future<void> setSpecies(List<String> speciesIds) async {
    final diverId = await _actingDiverId();
    // A shared library site this profile only reads keeps its list: removed
    // here, nothing could be added back.
    if (!await _repository.mayEditSite(_siteId, actingDiverId: diverId)) {
      return;
    }
    // Remove all existing
    await _repository.removeAllExpectedSpeciesForSite(_siteId);

    // Add new ones
    final entries = <SiteSpeciesEntry>[];
    for (final speciesId in speciesIds) {
      final entry = await _repository.addExpectedSpecies(
        siteId: _siteId,
        speciesId: speciesId,
        actingDiverId: diverId,
      );
      entries.add(entry);
    }

    state = entries;
  }

  void refresh() {
    logFailure(
      _loadExpectedSpecies(),
      SiteExpectedSpeciesNotifier,
      'load expected species',
    );
  }
}

/// Provider for managing expected species at a site
final siteExpectedSpeciesNotifierProvider =
    StateNotifierProvider.family<
      SiteExpectedSpeciesNotifier,
      List<SiteSpeciesEntry>,
      String
    >((ref, siteId) {
      final repository = ref.watch(speciesRepositoryProvider);
      return SiteExpectedSpeciesNotifier(
        repository,
        siteId,
        actingDiverId: () => ref.read(validatedCurrentDiverIdProvider.future),
      );
    });
