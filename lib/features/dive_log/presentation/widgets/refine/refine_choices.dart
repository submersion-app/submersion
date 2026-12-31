import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:submersion/core/ordering/id_order.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/dive_types/domain/dive_type_order.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_types/presentation/dive_type_display.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/providers/tag_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The records a dive filter offers to choose from, by the diver who owns
/// them. A null owner is the active diver, whose lists the rest of the app
/// already keeps loaded; a named one is the diver of a pushed dive list
/// (`otherDiveListOwnerProvider`), whose dives only their own records match.
typedef RefineChoices<T> = ProviderListenable<AsyncValue<List<T>>>;

RefineChoices<Tag> refineTags(String? owner) =>
    owner == null ? tagListNotifierProvider : _tagsOf(owner);

RefineChoices<Trip> refineTrips(String? owner) =>
    owner == null ? allTripsProvider : _tripsOf(owner);

RefineChoices<DiveCenter> refineDiveCenters(String? owner) =>
    owner == null ? allDiveCentersProvider : _diveCentersOf(owner);

RefineChoices<DiveComputer> refineDiveComputers(String? owner) =>
    owner == null ? allDiveComputersProvider : _diveComputersOf(owner);

RefineChoices<EquipmentItem> refineEquipment(String? owner) =>
    owner == null ? allEquipmentProvider : _equipmentOf(owner);

RefineChoices<Buddy> refineBuddies(String? owner) =>
    owner == null ? allBuddiesProvider : _buddiesOf(owner);

RefineChoices<DiveTypeEntity> refineDiveTypes(String? owner) =>
    owner == null ? diveTypesProvider : _diveTypesOf(owner);

RefineChoices<DiveRole> refineDiveRoles(String? owner) =>
    owner == null ? allDiveRolesProvider : _diveRolesOf(owner);

final _tagsOf = FutureProvider.autoDispose.family<List<Tag>, String>((
  ref,
  owner,
) {
  final repository = ref.watch(tagRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchTagsChanges());
  return repository.getAllTags(diverId: owner);
});

final _tripsOf = FutureProvider.autoDispose.family<List<Trip>, String>((
  ref,
  owner,
) {
  final repository = ref.watch(tripRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchTripsChanges());
  return repository.getAllTrips(diverId: owner);
});

final _diveCentersOf = FutureProvider.autoDispose
    .family<List<DiveCenter>, String>((ref, owner) {
      final repository = ref.watch(diveCenterRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchDiveCentersChanges());
      return repository.getAllDiveCenters(diverId: owner);
    });

final _diveComputersOf = FutureProvider.autoDispose
    .family<List<DiveComputer>, String>((ref, owner) {
      final repository = ref.watch(diveComputerRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchComputersChanges());
      return repository.getAllComputers(diverId: owner);
    });

final _equipmentOf = FutureProvider.autoDispose
    .family<List<EquipmentItem>, String>((ref, owner) {
      invalidateOnEquipmentListChanges(ref);
      return ref
          .watch(equipmentRepositoryProvider)
          .getAllEquipment(diverId: owner);
    });

final _buddiesOf = FutureProvider.autoDispose.family<List<Buddy>, String>((
  ref,
  owner,
) {
  final repository = ref.watch(buddyRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchHydratedBuddiesChanges());
  return repository.getAllBuddies(diverId: owner);
});

final _diveTypesOf = FutureProvider.autoDispose
    .family<List<DiveTypeEntity>, String>((ref, owner) async {
      final repository = ref.watch(diveTypeRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchDiveTypesChanges());
      final order = ref.watch(diveTypeOrderProvider);
      final l10n = l10nForLocaleTag(ref.watch(localeProvider));
      return orderDiveTypes(
        await repository.getAllDiveTypes(diverId: owner),
        order,
        idOf: (t) => t.id,
        nameOf: (t) => t.localizedName(l10n),
      );
    });

final _diveRolesOf = FutureProvider.autoDispose.family<List<DiveRole>, String>((
  ref,
  owner,
) async {
  final repository = ref.watch(diveRoleRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchDiveRolesChanges());
  final order = ref.watch(diveRoleOrderProvider);
  return orderedByIds(
    await repository.getAllDiveRoles(diverId: owner),
    order,
    idOf: (r) => r.id,
  );
});
