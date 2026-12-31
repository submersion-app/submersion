import 'package:submersion/features/buddies/data/repositories/buddy_group_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/presentation/editing/buddy_card_ids.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_list.dart';

/// Every group holding [buddyId], for the sitting (issue #5814), as ids
/// alone: the other fields are blank, so another profile's group name or
/// centre never enters the sitting. The card names the active profile's
/// groups from its own list, and [writeBuddyGroupsForSitting] applies only
/// the ids the sitting changed, so another profile's membership is kept.
Future<List<BuddyGroup>> readBuddyGroupsForSitting(String buddyId) async => [
  for (final id in await BuddyGroupRepository().groupIdsContainingBuddy(
    buddyId,
  ))
    BuddyGroup(
      id: id,
      diverId: '',
      name: '',
      createdAt: DateTime.utc(1970),
      updatedAt: DateTime.utc(1970),
    ),
];

/// Applies the sitting's changes to [buddyId]'s groups: the groups added
/// since [loaded] gain the buddy, the groups removed lose it. A membership
/// a sync added meanwhile is left alone. Whether anything was written.
Future<bool> writeBuddyGroupsForSitting(
  String buddyId,
  List<BuddyGroup> loaded,
  List<BuddyGroup> current,
) async {
  final before = {for (final g in loaded) g.id};
  final after = {for (final g in current) g.id};
  final added = after.difference(before);
  final removed = before.difference(after);
  final repository = BuddyGroupRepository();
  for (final id in added) {
    await repository.addBuddyToGroup(id, buddyId);
  }
  for (final id in removed) {
    await repository.removeBuddyFromGroup(id, buddyId);
  }
  return added.isNotEmpty || removed.isNotEmpty;
}

/// A buddy's groups held in the buddy page's sitting (issue #5814). A
/// group the diver creates while picking exists at once, as a new tag does.
final buddyGroupsList = SittingList<Buddy, BuddyGroup>(
  key: 'buddy.groups',
  cardId: BuddyCardId.groups.name,
  read: (b) => readBuddyGroupsForSitting(b.id),
  write: (b, loaded, current) =>
      writeBuddyGroupsForSitting(b.id, loaded, current),
  same: (a, b) =>
      a.length == b.length &&
      {for (final g in a) g.id}.containsAll(b.map((g) => g.id)),
);
