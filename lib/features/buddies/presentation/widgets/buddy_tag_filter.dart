import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_query_providers.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';

/// The Buddies query that keeps the buddies tagged [tag] (issue #5814).
ConditionNode buddyTagQuery(Tag tag) => ConditionNode(
  FieldPath(const ['tags']),
  QueryOp.inList,
  ListValue([RefValue(tag.id, tag.name)]),
);

/// Opens the Buddies list showing only the buddies tagged [tag], the buddy
/// twin of `openCentersWithTag`. The list's query is replaced, not merged,
/// so a leftover condition cannot hide some of the tag's buddies.
void openBuddiesWithTag(BuildContext context, WidgetRef ref, Tag tag) {
  ref.read(buddyQueryProvider.notifier).state = buddyTagQuery(tag);
  context.go('/buddies');
}
