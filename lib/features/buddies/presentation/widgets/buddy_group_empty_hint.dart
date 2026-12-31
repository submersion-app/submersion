import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/buddies/domain/services/buddy_list_grouping.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_groups_menu_item.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Shown above a grouped Buddies list that has nothing to group by yet
/// (issue #5814): one line saying how groups or tags come about, and the
/// action that makes them.
class BuddyGroupEmptyHint extends StatelessWidget {
  const BuddyGroupEmptyHint({super.key, required this.groupBy});

  final BuddyGroupBy groupBy;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final byTag = groupBy == BuddyGroupBy.tag;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s12,
        Spacing.s8,
        Spacing.s4,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              byTag
                  ? l10n.buddies_group_emptyHintTags
                  : l10n.buddies_group_emptyHintGroups,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          TextButton(
            onPressed: () =>
                context.push(byTag ? '/tags' : buddyGroupsLocation),
            child: Text(
              byTag ? l10n.tags_manage_title : l10n.buddies_groups_manage,
            ),
          ),
        ],
      ),
    );
  }
}
