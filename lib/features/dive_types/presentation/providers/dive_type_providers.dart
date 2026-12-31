import 'dart:convert';

import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';

import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/dive_types/data/repositories/dive_type_repository.dart';
import 'package:submersion/features/dive_types/domain/dive_type_order.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_types/presentation/dive_type_display.dart';
import 'package:submersion/features/settings/presentation/providers/hidden_built_ins_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Repository provider
final diveTypeRepositoryProvider = Provider<DiveTypeRepository>((ref) {
  return DiveTypeRepository();
});

/// All dive types, built-in plus the current diver's custom ones, in the
/// diver's own order (issue #5418): alphabetical by the name shown in the
/// app's language until the diver reorders them on the Dive types page.
/// Every picker and the exports read the order from here.
///
/// Stays a [FutureProvider] so imperative `ref.read(diveTypesProvider.future)`
/// reads still resolve, while self-invalidating whenever the `dive_types` table
/// changes -- including when a sync applies remote changes -- so list UIs
/// refresh instead of serving a cached one-shot snapshot.
final diveTypesProvider = FutureProvider<List<DiveTypeEntity>>((ref) async {
  final repository = ref.watch(diveTypeRepositoryProvider);
  final validatedDiverId = await ref.watch(
    validatedCurrentDiverIdProvider.future,
  );
  ref.invalidateSelfWhen(repository.watchDiveTypesChanges());
  final order = ref.watch(diveTypeOrderProvider);
  final l10n = l10nForLocaleTag(ref.watch(localeProvider));
  final types = await repository.getAllDiveTypes(diverId: validatedDiverId);
  return orderDiveTypes(
    types,
    order,
    idOf: (t) => t.id,
    nameOf: (t) => t.localizedName(l10n),
  );
});

/// The active diver's own order of dive types as ids (issue #5418), or null
/// for alphabetical.
///
/// Selects a JSON key rather than the list itself, so readers rebuild only
/// when the order changes, not on every settings write.
final diveTypeOrderProvider = Provider<List<String>?>((ref) {
  final key = ref.watch(
    settingsProvider.select(
      (settings) => settings.diveTypeOrder == null
          ? null
          : jsonEncode(settings.diveTypeOrder),
    ),
  );
  if (key == null) return null;
  return List.unmodifiable((jsonDecode(key) as List).cast<String>());
});

/// Each dive type id's position in [diveTypesProvider]'s order, for sorting a
/// dive's own type ids (its badges, its detail row) once per list rather
/// than per row. Empty until the types load.
final diveTypeRanksProvider = Provider<Map<String, int>>((ref) {
  final types = ref.watch(diveTypesProvider).value;
  if (types == null) return const {};
  return diveTypeRanks([for (final t in types) t.id]);
});

/// [diveTypesProvider] keyed by id, for surfaces that only hold a dive's type
/// ids, such as the exports, which name each type as the diver did (#1834).
///
/// A future rather than a snapshot of the loaded value: an export started
/// before the types finish loading must wait for them, not write every name
/// rebuilt from its id. Read it through [diveTypesByIdOrEmpty].
final diveTypesByIdProvider = FutureProvider<Map<String, DiveTypeEntity>>((
  ref,
) async {
  final types = await ref.watch(diveTypesProvider.future);
  return {for (final type in types) type.id: type};
});

/// Awaits [lookup] (a read of [diveTypesByIdProvider]), or yields an empty
/// map when it fails, so an export falls back to names rebuilt from ids
/// rather than failing: the dives CSV still carries each type's id.
Future<Map<String, DiveTypeEntity>> diveTypesByIdOrEmpty(
  Future<Map<String, DiveTypeEntity>> lookup,
) async {
  try {
    return await lookup;
  } catch (e, stackTrace) {
    LoggerService.forClass(DiveTypeEntity).warning(
      'Exporting dive types under names rebuilt from their ids',
      error: e,
      stackTrace: stackTrace,
    );
    return const {};
  }
}

/// The active diver's starred dive type ids (issue #4413), which the dive type
/// pickers list first.
///
/// Selects a sorted JSON key rather than the set itself, since every settings
/// load decodes a fresh Set: this way a picker rebuilds only when the
/// favourites change, not on every settings write. JSON rather than a joined
/// string, so a blank id (what a custom type named in a non-Latin script
/// slugs to) survives the round trip.
final favouriteDiveTypeIdsProvider = Provider<Set<String>>((ref) {
  final key = ref.watch(
    settingsProvider.select(
      (settings) => jsonEncode(settings.favouriteDiveTypeIds.toList()..sort()),
    ),
  );
  final ids = (jsonDecode(key) as List).cast<String>();
  return ids.isEmpty ? const {} : ids.toSet();
});

/// The favourites a picker that still lists hidden built-ins may lift to the
/// top: hiding wins over a star (issue #4413), so a hidden built-in keeps its
/// usual place there.
final liftedFavouriteDiveTypeIdsProvider = Provider<Set<String>>((ref) {
  final favourites = ref.watch(favouriteDiveTypeIdsProvider);
  final hidden = ref.watch(hiddenBuiltInIdsProvider(BuiltInCatalog.diveTypes));
  if (hidden.isEmpty) return favourites;
  return favourites.difference(hidden);
});

/// Built-in dive types only
final builtInDiveTypesProvider = FutureProvider<List<DiveTypeEntity>>((
  ref,
) async {
  final repository = ref.watch(diveTypeRepositoryProvider);
  // Built-ins are seeded rather than static: an adopt/wipe of the reference
  // data rewrites them.
  ref.invalidateSelfWhen(repository.watchDiveTypesChanges());
  return repository.getBuiltInDiveTypes();
});

/// Custom (user-defined) dive types only for the current diver
final customDiveTypesProvider = FutureProvider<List<DiveTypeEntity>>((
  ref,
) async {
  final repository = ref.watch(diveTypeRepositoryProvider);
  final validatedDiverId = await ref.watch(
    validatedCurrentDiverIdProvider.future,
  );
  ref.invalidateSelfWhen(repository.watchDiveTypesChanges());
  return repository.getCustomDiveTypes(diverId: validatedDiverId);
});

/// Single dive type provider
final diveTypeProvider = FutureProvider.family<DiveTypeEntity?, String>((
  ref,
  id,
) async {
  final repository = ref.watch(diveTypeRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchDiveTypesChanges());
  return repository.getDiveTypeById(id);
});

/// Dive type statistics provider for the current diver
final diveTypeStatisticsProvider = FutureProvider<List<DiveTypeStatistic>>((
  ref,
) async {
  final repository = ref.watch(diveTypeRepositoryProvider);
  final validatedDiverId = await ref.watch(
    validatedCurrentDiverIdProvider.future,
  );
  ref.invalidateSelfWhen(repository.watchDiveTypesChanges());
  // Counts dives per type, so a merge or bulk delete changes the figures
  // without the dive_types table being written.
  ref.invalidateSelfWhen(ref.read(diveRepositoryProvider).watchDivesChanges());
  return repository.getDiveTypeStatistics(diverId: validatedDiverId);
});

/// Dive type list notifier for mutations
class DiveTypeListNotifier
    extends StateNotifier<AsyncValue<List<DiveTypeEntity>>> {
  final DiveTypeRepository _repository;
  final Ref _ref;
  String? _validatedDiverId;

  DiveTypeListNotifier(this._repository, this._ref)
    : super(const AsyncValue.loading()) {
    logFailure(
      _initializeAndLoad(),
      DiveTypeListNotifier,
      'initialize and load',
    );

    // Listen for diver changes and reload
    _ref.listen<String?>(currentDiverIdProvider, (previous, next) {
      if (previous != next) {
        // Immediately set state to loading to prevent showing stale data
        state = const AsyncValue.loading();

        // Invalidate the validated provider to ensure fresh data
        _ref.invalidate(validatedCurrentDiverIdProvider);
        _ref.invalidate(diveTypesProvider);
        _ref.invalidate(customDiveTypesProvider);
        _ref.invalidate(diveTypeStatisticsProvider);
        logFailure(
          _initializeAndLoad(),
          DiveTypeListNotifier,
          'initialize and load',
        );
      }
    });

    // Refresh when the dive_types table changes (e.g. a sync writes rows
    // directly). Cancelled on dispose (provider is autoDispose).
    final tableChangeSub = _repository.watchDiveTypesChanges().listen(
      (_) => _silentReloadDiveTypes(),
    );
    _ref.onDispose(tableChangeSub.cancel);
  }

  Future<void> _initializeAndLoad() async {
    // Get validated diver ID (falls back to default if current doesn't exist)
    final validatedId = await _ref.read(validatedCurrentDiverIdProvider.future);
    _validatedDiverId = validatedId;
    await _loadDiveTypes();
  }

  Future<void> _loadDiveTypes() async {
    state = const AsyncValue.loading();
    try {
      final diveTypes = await _repository.getAllDiveTypes(
        diverId: _validatedDiverId,
      );
      state = AsyncValue.data(diveTypes);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  /// Reload without flipping to a loading state, so table-driven refreshes
  /// (e.g. after a sync write) do not flash a spinner over existing data.
  /// Resolves the validated diver id first so a tick arriving before
  /// initialization completes still scopes the query correctly (otherwise a
  /// null diver id would drop custom dive types).
  Future<void> _silentReloadDiveTypes() async {
    try {
      _validatedDiverId = await _ref.read(
        validatedCurrentDiverIdProvider.future,
      );
      final diveTypes = await _repository.getAllDiveTypes(
        diverId: _validatedDiverId,
      );
      if (mounted) state = AsyncValue.data(diveTypes);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  Future<void> refresh() async {
    await _loadDiveTypes();
    _ref.invalidate(diveTypesProvider);
  }

  /// Add a new custom dive type
  Future<DiveTypeEntity> addDiveType(DiveTypeEntity diveType) async {
    // Get fresh validated diver ID before creating
    final validatedId = await _ref.read(validatedCurrentDiverIdProvider.future);

    // Always set diverId to the current validated diver for new items
    final diveTypeWithDiver = validatedId != null
        ? diveType.copyWith(diverId: validatedId)
        : diveType;
    final newDiveType = await _repository.createDiveType(diveTypeWithDiver);
    await _loadDiveTypes();
    _ref.invalidate(diveTypesProvider);
    _ref.invalidate(diveTypeStatisticsProvider);
    _ref.invalidate(customDiveTypesProvider);
    return newDiveType;
  }

  /// Add a custom dive type by name (generates ID automatically)
  /// Throws if no valid diver profile exists
  Future<DiveTypeEntity> addDiveTypeByName(
    String name, {
    String? shortName,
  }) async {
    // Get fresh validated diver ID before creating
    final validatedId = await _ref.read(validatedCurrentDiverIdProvider.future);

    if (validatedId == null) {
      throw Exception('Cannot create custom dive type without a diver profile');
    }

    final trimmedShortName = shortName?.trim();
    final diveType = DiveTypeEntity.create(
      id: DiveTypeEntity.generateSlug(name),
      name: name.trim(),
      diverId: validatedId,
      shortName: trimmedShortName?.isNotEmpty == true ? trimmedShortName : null,
    );
    return addDiveType(diveType);
  }

  /// Update an existing custom dive type
  Future<void> updateDiveType(DiveTypeEntity diveType) async {
    await _repository.updateDiveType(diveType);
    await _loadDiveTypes();
    _ref.invalidate(diveTypesProvider);
    _ref.invalidate(diveTypeStatisticsProvider);
    _ref.invalidate(customDiveTypesProvider);
  }

  /// Set which badge rows a type's badge appears in. Allowed on built-in
  /// types too, unlike [updateDiveType] (see
  /// [DiveTypeRepository.setDiveTypeVisibility]).
  Future<void> setDiveTypeVisibility(
    String id, {
    required bool showInDetailHeader,
    required bool showInListView,
  }) async {
    await _repository.setDiveTypeVisibility(
      id,
      showInDetailHeader: showInDetailHeader,
      showInListView: showInListView,
    );
    await _loadDiveTypes();
    _ref.invalidate(diveTypesProvider);
    _ref.invalidate(diveTypeStatisticsProvider);
    _ref.invalidate(customDiveTypesProvider);
  }

  /// Delete a custom dive type (built-in types cannot be deleted)
  Future<void> deleteDiveType(String id) async {
    await _repository.deleteDiveType(id);
    await _loadDiveTypes();
    _ref.invalidate(diveTypesProvider);
    _ref.invalidate(diveTypeStatisticsProvider);
    _ref.invalidate(customDiveTypesProvider);
  }

  /// Check if a dive type is in use
  Future<bool> isDiveTypeInUse(String id) async {
    return _repository.isDiveTypeInUse(id);
  }
}

final diveTypeListNotifierProvider =
    StateNotifierProvider.autoDispose<
      DiveTypeListNotifier,
      AsyncValue<List<DiveTypeEntity>>
    >((ref) {
      final repository = ref.watch(diveTypeRepositoryProvider);
      // Watch the current diver ID so the provider rebuilds when it changes
      ref.watch(currentDiverIdProvider);
      return DiveTypeListNotifier(repository, ref);
    });
