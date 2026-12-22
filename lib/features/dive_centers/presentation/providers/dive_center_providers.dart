import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/models/sort_state_codec.dart';
import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/data/services/dive_center_api_service.dart';
import 'package:submersion/features/dive_centers/domain/constants/dive_center_field.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/domain/services/dive_center_price_sort.dart';
import 'package:submersion/features/dive_log/data/repositories/view_config_repository.dart';
import 'package:submersion/features/dive_log/presentation/providers/view_config_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/shared/models/entity_card_view_config.dart';
import 'package:submersion/shared/models/entity_table_config.dart';
import 'package:submersion/shared/providers/entity_table_config_providers.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Repository provider
final diveCenterRepositoryProvider = Provider<DiveCenterRepository>((ref) {
  return DiveCenterRepository();
});

/// All dive centers provider.
///
/// Self-invalidates whenever the `dive_centers` table changes -- including when
/// a sync applies remote changes -- so the list refreshes automatically, while
/// remaining a [FutureProvider] so imperative `ref.read(provider.future)` reads
/// still resolve.
final allDiveCentersProvider = FutureProvider<List<DiveCenter>>((ref) async {
  final repository = ref.watch(diveCenterRepositoryProvider);
  final validatedDiverId = await ref.watch(
    validatedCurrentDiverIdProvider.future,
  );
  ref.invalidateSelfWhen(repository.watchDiveCentersChanges());
  return repository.getAllDiveCenters(diverId: validatedDiverId);
});

/// Dive center sort state provider
///
/// Comes back as the diver left it (issue #3748): the active diver's saved
/// sort, or the starting order below when there is none (or this build
/// cannot read it). Change it through `ListArrangementWrites`.
final diveCenterSortProvider = Provider<SortState<DiveCenterSortField>>(
  (ref) =>
      decodeSortState(
        ref.watch(
          settingsProvider.select((s) => s.listArrangements.diveCenterSort),
        ),
        DiveCenterSortField.values,
      ) ??
      const SortState(
        field: DiveCenterSortField.name,
        direction: SortDirection.descending,
      ),
);

/// Apply sorting to a list of dive centers
///
/// [diveCounts] maps a center id to its dive count; a center missing from it
/// has none.
///
/// [singleDivePrices] maps a center id to the single-dive price it is
/// compared by (issue #5286), grouped by currency with [defaultCurrency]
/// first; a center with none comes last whichever way the sort runs.
List<DiveCenter> applyDiveCenterSorting(
  List<DiveCenter> centers,
  SortState<DiveCenterSortField> sort,
  Map<String, int> diveCounts, {
  Map<String, DiveCenterPrice> singleDivePrices = const {},
  String defaultCurrency = 'USD',
}) {
  final sorted = List<DiveCenter>.from(centers);

  int compareNames(DiveCenter a, DiveCenter b) =>
      compareTextForSort(a.name, b.name);

  final ascending = sort.direction == SortDirection.ascending;

  sorted.sort((a, b) {
    switch (sort.field) {
      case DiveCenterSortField.name:
        // For text fields, invert direction (user expects descending = A→Z)
        final comparison = compareNames(a, b);
        return ascending ? -comparison : comparison;
      case DiveCenterSortField.diveCount:
        final comparison = (diveCounts[a.id] ?? 0).compareTo(
          diveCounts[b.id] ?? 0,
        );
        // Ties read A to Z whichever way the counts run.
        if (comparison == 0) return compareNames(a, b);
        return ascending ? comparison : -comparison;
      case DiveCenterSortField.singleDivePrice:
        final pa = singleDivePrices[a.id];
        final pb = singleDivePrices[b.id];
        final sameCurrency =
            pa != null &&
            pb != null &&
            (pa.currency ?? defaultCurrency) ==
                (pb.currency ?? defaultCurrency);
        final comparison = compareBySingleDivePrice(
          pa,
          pb,
          defaultCurrency: defaultCurrency,
        );
        if (comparison == 0) return compareNames(a, b);
        // Only the amount within a currency turns; the currency order and
        // the centers without a price stay put.
        return sameCurrency && !ascending ? -comparison : comparison;
    }
  });

  return sorted;
}

/// Single dive center provider
final diveCenterByIdProvider = FutureProvider.family<DiveCenter?, String>((
  ref,
  id,
) async {
  final repository = ref.watch(diveCenterRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchDiveCentersChanges());
  return repository.getDiveCenterById(id);
});

/// Dive centers with coordinates (for map view)
final diveCentersWithCoordinatesProvider = FutureProvider<List<DiveCenter>>((
  ref,
) async {
  final repository = ref.watch(diveCenterRepositoryProvider);
  final validatedDiverId = await ref.watch(
    validatedCurrentDiverIdProvider.future,
  );
  ref.invalidateSelfWhen(repository.watchDiveCentersChanges());
  return repository.getDiveCentersWithCoordinates(diverId: validatedDiverId);
});

/// Dive center search provider
final diveCenterSearchProvider =
    FutureProvider.family<List<DiveCenter>, String>((ref, query) async {
      final validatedDiverId = await ref.watch(
        validatedCurrentDiverIdProvider.future,
      );
      if (query.isEmpty) {
        return ref.watch(allDiveCentersProvider).value ?? [];
      }
      final repository = ref.watch(diveCenterRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchDiveCentersChanges());
      return repository.searchDiveCenters(query, diverId: validatedDiverId);
    });

/// Dive centers by country provider
final diveCentersByCountryProvider =
    FutureProvider.family<List<DiveCenter>, String>((ref, country) async {
      final repository = ref.watch(diveCenterRepositoryProvider);
      final validatedDiverId = await ref.watch(
        validatedCurrentDiverIdProvider.future,
      );
      ref.invalidateSelfWhen(repository.watchDiveCentersChanges());
      return repository.getDiveCentersByCountry(
        country,
        diverId: validatedDiverId,
      );
    });

/// All countries with dive centers
final diveCenterCountriesProvider = FutureProvider<List<String>>((ref) async {
  final repository = ref.watch(diveCenterRepositoryProvider);
  final validatedDiverId = await ref.watch(
    validatedCurrentDiverIdProvider.future,
  );
  ref.invalidateSelfWhen(repository.watchDiveCentersChanges());
  return repository.getCountries(diverId: validatedDiverId);
});

/// Dive count per center id, shared by every list, table and detail view. A
/// center with no counted dives is absent from the map.
final diveCenterDiveCountsProvider = FutureProvider<Map<String, int>>((
  ref,
) async {
  final repository = ref.watch(diveCenterRepositoryProvider);
  // The counts read the `dives` table, so self-invalidate whenever dives
  // change (e.g. after a sync) to keep them fresh.
  ref.invalidateSelfWhen(ref.read(diveRepositoryProvider).watchDivesChanges());
  return repository.getDiveCountsByCenter();
});

/// Dive count for a center, picked out of [diveCenterDiveCountsProvider]: it
/// runs no query of its own, and a dive at another center rebuilds nothing
/// here.
final diveCenterDiveCountProvider = FutureProvider.family<int, String>((
  ref,
  centerId,
) {
  // Handed back directly once the counts are known: a rebuild that waited
  // would pass through loading, which `when` and `valueOrNull` show as a
  // missing count. Only one branch is watched, or the map arriving would
  // rebuild this mid-wait and strand a read nothing is listening to.
  if (ref.read(diveCenterDiveCountsProvider).hasValue) {
    return ref.watch(
      diveCenterDiveCountsProvider.select(
        (counts) => counts.value?[centerId] ?? 0,
      ),
    );
  }
  return ref.watch(
    diveCenterDiveCountsProvider.selectAsync((counts) => counts[centerId] ?? 0),
  );
});

/// Dive center list notifier for mutations
class DiveCenterListNotifier
    extends StateNotifier<AsyncValue<List<DiveCenter>>> {
  final DiveCenterRepository _repository;
  final Ref _ref;
  String? _validatedDiverId;

  DiveCenterListNotifier(this._repository, this._ref)
    : super(const AsyncValue.loading()) {
    logFailure(
      _initializeAndLoad(),
      DiveCenterListNotifier,
      'initialize and load',
    );

    // Listen for diver changes and reload
    _ref.listen<String?>(currentDiverIdProvider, (previous, next) {
      if (previous != next) {
        state = const AsyncValue.loading();
        _ref.invalidate(validatedCurrentDiverIdProvider);
        _ref.invalidate(allDiveCentersProvider);
        logFailure(
          _initializeAndLoad(),
          DiveCenterListNotifier,
          'initialize and load',
        );
      }
    });

    // Auto-refresh when the `dive_centers` table changes (e.g. after a sync).
    final centersChangeSub = _repository.watchDiveCentersChanges().listen(
      (_) => _silentReload(),
    );
    _ref.onDispose(centersChangeSub.cancel);
  }

  Future<void> _initializeAndLoad() async {
    state = const AsyncValue.loading();
    final validatedId = await _ref.read(validatedCurrentDiverIdProvider.future);
    _validatedDiverId = validatedId;
    await _loadDiveCenters();
  }

  Future<void> _loadDiveCenters() async {
    state = const AsyncValue.loading();
    try {
      final centers = await _repository.getAllDiveCenters(
        diverId: _validatedDiverId,
      );
      state = AsyncValue.data(centers);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  /// Silent reload used when the `dive_centers` table changes (e.g. after a
  /// sync). Mirrors [_loadDiveCenters] but never flips state to loading, so the
  /// list refreshes in place without flashing a spinner.
  Future<void> _silentReload() async {
    try {
      // Resolve the validated diver id first: a tick can arrive before
      // _initializeAndLoad() has populated _validatedDiverId, which would
      // otherwise query with diverId: null and return unscoped centers.
      _validatedDiverId = await _ref.read(
        validatedCurrentDiverIdProvider.future,
      );
      final centers = await _repository.getAllDiveCenters(
        diverId: _validatedDiverId,
      );
      if (mounted) state = AsyncValue.data(centers);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  /// [_silentReload] for a caller that has just written, so the list stays on
  /// screen.
  Future<void> reloadQuietly() => _silentReload();

  Future<void> refresh() async {
    // Get fresh validated diver ID before loading
    final validatedId = await _ref.read(validatedCurrentDiverIdProvider.future);
    _validatedDiverId = validatedId;
    await _loadDiveCenters();
    _ref.invalidate(allDiveCentersProvider);
    _ref.invalidate(diveCentersWithCoordinatesProvider);
    _ref.invalidate(diveCenterCountriesProvider);
  }

  Future<DiveCenter> addDiveCenter(DiveCenter center) async {
    // Get fresh validated diver ID before creating
    final validatedId = await _ref.read(validatedCurrentDiverIdProvider.future);

    // Always set diverId to the current validated diver for new items
    final centerWithDiver = validatedId != null
        ? center.copyWith(diverId: validatedId)
        : center;
    final newCenter = await _repository.createDiveCenter(centerWithDiver);
    await refresh();
    return newCenter;
  }

  Future<void> updateDiveCenter(DiveCenter center) async {
    await _repository.updateDiveCenter(center);
    await refresh();
    _ref.invalidate(diveCenterByIdProvider(center.id));
  }

  Future<void> deleteDiveCenter(String id) async {
    await _repository.deleteDiveCenter(id);
    await refresh();
  }
}

final diveCenterListNotifierProvider =
    StateNotifierProvider<DiveCenterListNotifier, AsyncValue<List<DiveCenter>>>(
      (ref) {
        final repository = ref.watch(diveCenterRepositoryProvider);
        return DiveCenterListNotifier(repository, ref);
      },
    );

// =============================================================================
// External Dive Center Import Providers
// =============================================================================

/// API service provider for external dive centers
final diveCenterApiServiceProvider = Provider<DiveCenterApiService>((ref) {
  return DiveCenterApiService();
});

/// State for external dive center search
class ExternalCenterSearchState {
  final bool isLoading;
  final String query;
  final List<ExternalDiveCenter> centers;
  final List<DiveCenter> localCenters;
  final String? errorMessage;

  const ExternalCenterSearchState({
    this.isLoading = false,
    this.query = '',
    this.centers = const [],
    this.localCenters = const [],
    this.errorMessage,
  });

  bool get hasResults => centers.isNotEmpty || localCenters.isNotEmpty;
  bool get hasExternalResults => centers.isNotEmpty;
  bool get hasLocalResults => localCenters.isNotEmpty;
  bool get hasError => errorMessage != null && errorMessage!.isNotEmpty;

  ExternalCenterSearchState copyWith({
    bool? isLoading,
    String? query,
    List<ExternalDiveCenter>? centers,
    List<DiveCenter>? localCenters,
    String? errorMessage,
  }) {
    return ExternalCenterSearchState(
      isLoading: isLoading ?? this.isLoading,
      query: query ?? this.query,
      centers: centers ?? this.centers,
      localCenters: localCenters ?? this.localCenters,
      errorMessage: errorMessage,
    );
  }
}

/// Notifier for external dive center search
class ExternalCenterSearchNotifier
    extends StateNotifier<ExternalCenterSearchState> {
  final DiveCenterApiService _apiService;
  final DiveCenterRepository _repository;
  final Ref _ref;

  ExternalCenterSearchNotifier(this._apiService, this._repository, this._ref)
    : super(const ExternalCenterSearchState());

  Future<void> search(String query) async {
    if (query.trim().isEmpty) {
      state = const ExternalCenterSearchState();
      return;
    }

    state = state.copyWith(isLoading: true, query: query, errorMessage: null);

    try {
      // Search both local and external in parallel
      final validatedDiverId = await _ref.read(
        validatedCurrentDiverIdProvider.future,
      );
      final localFuture = _repository.searchDiveCenters(
        query,
        diverId: validatedDiverId,
      );
      final externalFuture = _apiService.searchCenters(query);

      final results = await Future.wait([localFuture, externalFuture]);
      final localResults = results[0] as List<DiveCenter>;
      final externalResult = results[1] as DiveCenterSearchResult;

      state = state.copyWith(
        isLoading: false,
        localCenters: localResults,
        centers: externalResult.centers,
        errorMessage: externalResult.errorMessage,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Search failed: $e',
      );
    }
  }

  Future<DiveCenter?> importCenter(ExternalDiveCenter external) async {
    try {
      final validatedDiverId = await _ref.read(
        validatedCurrentDiverIdProvider.future,
      );
      final center = external.toDiveCenter(diverId: validatedDiverId);
      final notifier = _ref.read(diveCenterListNotifierProvider.notifier);
      final imported = await notifier.addDiveCenter(center);
      return imported;
    } catch (e) {
      return null;
    }
  }

  void clear() {
    state = const ExternalCenterSearchState();
  }
}

/// Provider for external dive center search
final externalCenterSearchProvider =
    StateNotifierProvider<
      ExternalCenterSearchNotifier,
      ExternalCenterSearchState
    >((ref) {
      final apiService = ref.watch(diveCenterApiServiceProvider);
      final repository = ref.watch(diveCenterRepositoryProvider);
      return ExternalCenterSearchNotifier(apiService, repository, ref);
    });

// =============================================================================
// Highlighted Dive Center
// =============================================================================

/// Currently highlighted dive center ID.
///
/// Used in three contexts:
/// 1. Table row highlight — set on single-tap in table mode; drives the detail
///    pane via [TableModeLayout].
/// 2. Map selection highlight — consumed by the map overlay to tint the
///    selected marker when the user picks a center from the list.
/// 3. Phone-mode last-visited list tint — set when the user taps a center in
///    detailed or compact phone view so the item remains visually highlighted
///    on back-navigation.
final highlightedDiveCenterIdProvider = StateProvider<String?>((ref) => null);

// =============================================================================
// Dive Center Table View Config
// =============================================================================

/// Provider for the dive center table view column configuration.
///
/// Persists column visibility, order, widths, and sort state per diver using
/// [ViewConfigRepository] under the key 'table_dive_centers'.
final diveCenterTableConfigProvider =
    StateNotifierProvider<
      EntityTableConfigNotifier<DiveCenterField>,
      EntityTableViewConfig<DiveCenterField>
    >((ref) {
      final notifier = EntityTableConfigNotifier<DiveCenterField>(
        defaultConfig: EntityTableViewConfig<DiveCenterField>(
          columns: [
            EntityTableColumnConfig(
              field: DiveCenterField.centerName,
              isPinned: true,
            ),
            EntityTableColumnConfig(field: DiveCenterField.city),
            EntityTableColumnConfig(field: DiveCenterField.country),
            EntityTableColumnConfig(field: DiveCenterField.phone),
            EntityTableColumnConfig(field: DiveCenterField.diveCount),
            EntityTableColumnConfig(field: DiveCenterField.rating),
          ],
        ),
        fieldFromName: DiveCenterFieldAdapter.instance.fieldFromName,
      );
      final diverId = ref.watch(currentDiverIdProvider);
      if (diverId != null) {
        final repo = ref.watch(viewConfigRepositoryProvider);
        notifier.init(repo, diverId, 'table_dive_centers');
      }
      return notifier;
    });

// =============================================================================
// Dive Center Card View Config
// =============================================================================

/// Default card slot configuration for the detailed dive center card view.
final diveCenterDetailedCardConfigProvider =
    StateProvider<EntityCardViewConfig<DiveCenterField>>(
      (ref) => const EntityCardViewConfig<DiveCenterField>(
        slots: [
          EntityCardSlotConfig(
            slotId: 'title',
            field: DiveCenterField.centerName,
          ),
          EntityCardSlotConfig(slotId: 'subtitle', field: DiveCenterField.city),
          EntityCardSlotConfig(slotId: 'stat1', field: DiveCenterField.country),
          EntityCardSlotConfig(
            slotId: 'stat2',
            field: DiveCenterField.diveCount,
          ),
        ],
        extraFields: [],
      ),
    );

/// Default card slot configuration for the compact dive center card view.
final diveCenterCompactCardConfigProvider =
    StateProvider<EntityCardViewConfig<DiveCenterField>>(
      (ref) => const EntityCardViewConfig<DiveCenterField>(
        slots: [
          EntityCardSlotConfig(
            slotId: 'title',
            field: DiveCenterField.centerName,
          ),
          EntityCardSlotConfig(slotId: 'subtitle', field: DiveCenterField.city),
          EntityCardSlotConfig(slotId: 'stat1', field: DiveCenterField.country),
          EntityCardSlotConfig(
            slotId: 'stat2',
            field: DiveCenterField.diveCount,
          ),
        ],
      ),
    );
