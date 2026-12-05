import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_card_ids.dart';
import 'package:submersion/features/tags/data/repositories/tag_link_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_list.dart';

/// A dive centre's tags held in its page's sitting (issue #5286), such as
/// "want to try" or "avoid". Only which tags the centre carries is held: a
/// tag the diver creates while picking exists at once. At Save the
/// sitting's removals and additions are applied over what is stored then,
/// so a tag a sync added meanwhile stays.
final diveCenterTagsList = SittingList<DiveCenter, Tag>(
  key: 'diveCenter.tags',
  cardId: DiveCenterCardId.tags.name,
  read: (c) => TagLinkRepository(TagScope.centers).getTagsFor(c.id),
  write: (c, loaded, current) async {
    final repository = TagLinkRepository(TagScope.centers);
    final stored = [for (final t in await repository.getTagsFor(c.id)) t.id];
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
    await repository.replaceTags(c.id, merged, notify: false);
    return true;
  },
  same: (a, b) =>
      a.length == b.length &&
      {for (final t in a) t.id}.containsAll(b.map((t) => t.id)),
);
