import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/editing/buddy_card_ids.dart';
import 'package:submersion/features/tags/data/repositories/tag_link_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_list.dart';

/// A buddy's tags held in the buddy page's sitting (issue #5814), the twin
/// of the dive centre's. Only which tags the buddy carries is held: a tag
/// the diver creates while picking exists at once. At Save the sitting's
/// removals and additions are applied over what is stored then, so a tag a
/// sync added meanwhile stays.
final buddyTagsList = SittingList<Buddy, Tag>(
  key: 'buddy.tags',
  cardId: BuddyCardId.tags.name,
  read: (b) => TagLinkRepository(TagScope.buddies).getTagsFor(b.id),
  write: (b, loaded, current) async {
    final repository = TagLinkRepository(TagScope.buddies);
    final stored = [for (final t in await repository.getTagsFor(b.id)) t.id];
    final removed = {for (final t in loaded) t.id}
      ..removeAll(current.map((t) => t.id));
    final merged = [
      for (final id in stored)
        if (!removed.contains(id)) id,
      for (final t in current)
        if (!stored.contains(t.id)) t.id,
    ];
    if (merged.toSet().length == stored.toSet().length &&
        merged.toSet().containsAll(stored)) {
      return false;
    }
    await repository.replaceTags(b.id, merged, notify: false);
    return true;
  },
  same: (a, b) =>
      a.length == b.length &&
      {for (final t in a) t.id}.containsAll(b.map((t) => t.id)),
);
