import 'dart:convert';

import 'package:submersion/core/ordering/id_order.dart';
import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/dive_roles/data/repositories/dive_role_repository.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/core/services/logger_service.dart';

/// Repository provider
final diveRoleRepositoryProvider = Provider<DiveRoleRepository>((ref) {
  return DiveRoleRepository();
});

/// All dive roles, built-in plus the current diver's custom ones, in the
/// diver's own order (issue #5581): built-ins in seed order, then custom
/// roles, until the diver reorders them on the Dive roles page. Every role
/// picker reads the order from here. Display only: the primary role a set
/// stores keeps `DiveRoleSet`'s canonical order.
///
/// Stays a [FutureProvider] so imperative `ref.read(...future)` reads still
/// resolve, while self-invalidating whenever the `dive_roles` table changes
/// -- including when a sync applies remote changes.
final allDiveRolesProvider = FutureProvider<List<DiveRole>>((ref) async {
  final repository = ref.watch(diveRoleRepositoryProvider);
  final validatedDiverId = await ref.watch(
    validatedCurrentDiverIdProvider.future,
  );
  ref.invalidateSelfWhen(repository.watchDiveRolesChanges());
  final order = ref.watch(diveRoleOrderProvider);
  final roles = await repository.getAllDiveRoles(diverId: validatedDiverId);
  return orderedByIds(roles, order, idOf: (r) => r.id);
});

/// The active diver's own order of dive roles as ids (issue #5581), or null
/// for the default order.
///
/// Selects a JSON key rather than the list itself, so readers rebuild only
/// when the order changes, not on every settings write.
final diveRoleOrderProvider = Provider<List<String>?>((ref) {
  final key = ref.watch(
    settingsProvider.select(
      (settings) => settings.diveRoleOrder == null
          ? null
          : jsonEncode(settings.diveRoleOrder),
    ),
  );
  if (key == null) return null;
  return List.unmodifiable((jsonDecode(key) as List).cast<String>());
});

/// Each dive role id's position in [allDiveRolesProvider]'s order, for
/// sorting the people on a dive and their roles once per list rather than
/// per row. Empty until the roles load.
final diveRoleRanksProvider = Provider<Map<String, int>>((ref) {
  final roles = ref.watch(allDiveRolesProvider).value;
  if (roles == null) return const {};
  return idRanks([for (final r in roles) r.id]);
});

/// id -> DiveRole lookup for cheap display resolution.
final diveRoleMapProvider = FutureProvider<Map<String, DiveRole>>((ref) async {
  final roles = await ref.watch(allDiveRolesProvider.future);
  return {for (final role in roles) role.id: role};
});

/// Awaits [lookup] (a read of [diveRoleMapProvider]), or yields an empty map
/// when it fails, so a PDF export prints the diver's own roles under their
/// raw ids rather than failing (issue #1221).
Future<Map<String, DiveRole>> diveRoleMapOrEmpty(
  Future<Map<String, DiveRole>> lookup,
) async {
  try {
    return await lookup;
  } catch (e, stackTrace) {
    LoggerService.forClass(DiveRole).warning(
      'Exporting dive roles under their raw ids',
      error: e,
      stackTrace: stackTrace,
    );
    return const {};
  }
}

/// Dive role list notifier for mutations
class DiveRoleListNotifier extends StateNotifier<AsyncValue<List<DiveRole>>> {
  final DiveRoleRepository _repository;
  final Ref _ref;
  String? _validatedDiverId;

  DiveRoleListNotifier(this._repository, this._ref)
    : super(const AsyncValue.loading()) {
    logFailure(
      _initializeAndLoad(),
      DiveRoleListNotifier,
      'initialize and load',
    );

    // Listen for diver changes and reload
    _ref.listen<String?>(currentDiverIdProvider, (previous, next) {
      if (previous != next) {
        state = const AsyncValue.loading();
        _ref.invalidate(validatedCurrentDiverIdProvider);
        _ref.invalidate(allDiveRolesProvider);
        logFailure(
          _initializeAndLoad(),
          DiveRoleListNotifier,
          'initialize and load',
        );
      }
    });

    // Refresh when the dive_roles table changes (e.g. a sync writes rows
    // directly). Cancelled on dispose (provider is autoDispose).
    final tableChangeSub = _repository.watchDiveRolesChanges().listen(
      (_) => _silentReloadDiveRoles(),
    );
    _ref.onDispose(tableChangeSub.cancel);
  }

  Future<void> _initializeAndLoad() async {
    final validatedId = await _ref.read(validatedCurrentDiverIdProvider.future);
    _validatedDiverId = validatedId;
    await _loadDiveRoles();
  }

  Future<void> _loadDiveRoles() async {
    // Every assignment is mounted-guarded, matching _silentReloadDiveRoles:
    // this runs after the await in _initializeAndLoad, so the notifier can
    // already be disposed by the time the first one lands.
    if (!mounted) return;
    state = const AsyncValue.loading();
    try {
      final roles = await _repository.getAllDiveRoles(
        diverId: _validatedDiverId,
      );
      if (mounted) state = AsyncValue.data(roles);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  /// Reload without flipping to a loading state, so table-driven refreshes
  /// (e.g. after a sync write) do not flash a spinner over existing data.
  Future<void> _silentReloadDiveRoles() async {
    try {
      _validatedDiverId = await _ref.read(
        validatedCurrentDiverIdProvider.future,
      );
      final roles = await _repository.getAllDiveRoles(
        diverId: _validatedDiverId,
      );
      if (mounted) state = AsyncValue.data(roles);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  /// Refreshes [allDiveRolesProvider] after a write, if this notifier is still
  /// alive.
  ///
  /// The provider is `autoDispose`, and a mutation usually runs from a dialog
  /// whose route can drop this notifier's last listener while the write is
  /// still in flight -- touching `_ref` afterwards throws. Skipping the
  /// invalidate then costs nothing: `allDiveRolesProvider` self-invalidates
  /// from `watchDiveRolesChanges()`, so the committed row still reaches the UI.
  void _refreshAllDiveRoles() {
    if (mounted) _ref.invalidate(allDiveRolesProvider);
  }

  /// Add a custom dive role by name. Throws if no valid diver profile exists.
  Future<DiveRole> addDiveRoleByName(String name) async {
    final validatedId = await _ref.read(validatedCurrentDiverIdProvider.future);
    if (validatedId == null) {
      throw Exception('Cannot create custom dive role without a diver profile');
    }
    final created = await _repository.createDiveRole(
      name: name,
      diverId: validatedId,
    );
    await _loadDiveRoles();
    _refreshAllDiveRoles();
    return created;
  }

  /// Rename an existing custom dive role
  Future<void> renameDiveRole(String id, String name) async {
    await _repository.renameDiveRole(id, name);
    await _loadDiveRoles();
    _refreshAllDiveRoles();
  }

  /// Delete a custom dive role (built-in roles cannot be deleted)
  Future<void> deleteDiveRole(String id) async {
    await _repository.deleteDiveRole(id);
    await _loadDiveRoles();
    _refreshAllDiveRoles();
  }

  /// Check if a dive role is referenced by any dive
  Future<bool> isDiveRoleInUse(String id) async {
    return _repository.isDiveRoleInUse(id);
  }
}

final diveRoleListNotifierProvider =
    StateNotifierProvider.autoDispose<
      DiveRoleListNotifier,
      AsyncValue<List<DiveRole>>
    >((ref) {
      final repository = ref.watch(diveRoleRepositoryProvider);
      // Watch the current diver ID so the provider rebuilds when it changes
      ref.watch(currentDiverIdProvider);
      return DiveRoleListNotifier(repository, ref);
    });
