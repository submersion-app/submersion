import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/providers/ref_invalidate_on_change.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_group_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

/// Buddy groups (issue #5814). Every read is the active profile's: with no
/// active profile there are no groups.
final buddyGroupRepositoryProvider = Provider<BuddyGroupRepository>(
  (ref) => BuddyGroupRepository(),
);

/// Runs [read] for the active profile, refreshing whenever a group or a
/// member changes; [empty] when there is no active profile.
Future<T> _forActiveDiver<T>(
  Ref ref,
  T empty,
  Future<T> Function(BuddyGroupRepository repository, String diverId) read,
) async {
  final repository = ref.watch(buddyGroupRepositoryProvider);
  final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  ref.invalidateSelfWhen(repository.watchChanges());
  if (diverId == null) return empty;
  return read(repository, diverId);
}

/// The active profile's groups, alphabetical.
final buddyGroupsProvider = FutureProvider<List<BuddyGroup>>(
  (ref) => _forActiveDiver(
    ref,
    const <BuddyGroup>[],
    (r, diverId) => r.getGroups(diverId: diverId),
  ),
);

/// Buddy id to the ids of the active profile's groups the buddy is in.
final buddyGroupMembershipProvider = FutureProvider<Map<String, Set<String>>>(
  (ref) => _forActiveDiver(
    ref,
    const <String, Set<String>>{},
    (r, diverId) => r.membershipByBuddy(diverId: diverId),
  ),
);

/// The active profile's groups that link a dive centre: its people.
final buddyGroupsForCenterProvider =
    FutureProvider.family<List<BuddyGroup>, String>(
      (ref, centerId) => _forActiveDiver(
        ref,
        const <BuddyGroup>[],
        (r, diverId) => r.groupsForCenter(centerId, diverId: diverId),
      ),
    );

/// The active profile's groups a buddy is in.
final buddyGroupsForBuddyProvider =
    FutureProvider.family<List<BuddyGroup>, String>(
      (ref, buddyId) => _forActiveDiver(
        ref,
        const <BuddyGroup>[],
        (r, diverId) => r.groupsForBuddy(buddyId, diverId: diverId),
      ),
    );

/// One group by id, refreshed on change; null once deleted.
final buddyGroupProvider = FutureProvider.family<BuddyGroup?, String>((
  ref,
  id,
) {
  final repository = ref.watch(buddyGroupRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchChanges());
  return repository.getGroup(id);
});
