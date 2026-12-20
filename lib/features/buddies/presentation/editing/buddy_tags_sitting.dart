import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/editing/buddy_card_ids.dart';
import 'package:submersion/features/tags/data/repositories/tag_link_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_list.dart';

/// Applies the sitting's changes to [buddyId]'s tags (issue #5814): the
/// tags the diver added since [loaded] are linked, the ones removed are
/// unlinked, over what is stored now. A tag a sync added meanwhile stays,
/// and one a sync removed stays removed. Whether anything was written.
Future<bool> writeBuddyTagsForSitting(
  String buddyId,
  List<Tag> loaded,
  List<Tag> current,
) async {
  final before = {for (final t in loaded) t.id};
  final after = {for (final t in current) t.id};
  final removed = before.difference(after);
  final added = [
    for (final t in current)
      if (!before.contains(t.id)) t.id,
  ];
  if (removed.isEmpty && added.isEmpty) return false;
  final repository = TagLinkRepository(TagScope.buddies);
  final stored = [for (final t in await repository.getTagsFor(buddyId)) t.id];
  final merged = [
    for (final id in stored)
      if (!removed.contains(id)) id,
    for (final id in added)
      if (!stored.contains(id)) id,
  ];
  if (merged.length == stored.length && merged.toSet().containsAll(stored)) {
    return false;
  }
  await repository.replaceTags(buddyId, merged, notify: false);
  return true;
}

/// A buddy's tags held in the buddy page's sitting (issue #5814), the twin
/// of the dive centre's. Only which tags the buddy carries is held: a tag
/// the diver creates while picking exists at once. See
/// [writeBuddyTagsForSitting] for Save.
final buddyTagsList = SittingList<Buddy, Tag>(
  key: 'buddy.tags',
  cardId: BuddyCardId.tags.name,
  read: (b) => TagLinkRepository(TagScope.buddies).getTagsFor(b.id),
  write: (b, loaded, current) =>
      writeBuddyTagsForSitting(b.id, loaded, current),
  same: (a, b) =>
      a.length == b.length &&
      {for (final t in a) t.id}.containsAll(b.map((t) => t.id)),
);
