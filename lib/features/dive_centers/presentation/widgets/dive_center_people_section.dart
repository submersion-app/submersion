import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_group_providers.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_groups_menu_item.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A dive centre's people (issue #5814): the members of the active
/// profile's buddy groups linked to the centre, a buddy in two of them
/// under both. With one
/// linked group the members are listed under the section title; with
/// several, under each group's name. A group name opens the group; a name
/// opens the buddy. Nothing, not even its divider, when no group links the
/// centre.
class DiveCenterPeopleSection extends ConsumerWidget {
  const DiveCenterPeopleSection({super.key, required this.centerId});

  final String centerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups =
        ref.watch(buddyGroupsForCenterProvider(centerId)).value ?? const [];
    if (groups.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final buddies = <String, Buddy>{
      for (final b in ref.watch(allBuddiesProvider).value ?? const <Buddy>[])
        b.id: b,
    };
    final sections = [
      for (final g in groups)
        (
          group: g,
          members: [for (final id in g.memberIds) ?buddies[id]]
            ..sort(
              (a, b) =>
                  compareTextForSort(a.labelWithSuffix, b.labelWithSuffix),
            ),
        ),
    ];
    final several = groups.length > 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: Spacing.s32),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l10n.diveCenters_detail_people,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (!several && offersLogbookChanges)
                TextButton(
                  onPressed: () =>
                      context.push('$buddyGroupsLocation/${groups.single.id}'),
                  child: Text(l10n.buddies_groups_edit),
                ),
            ],
          ),
        ),
        for (final s in sections) ...[
          if (several)
            ListTile(
              dense: true,
              leading: const Icon(Icons.storefront_outlined),
              title: Text(
                s.group.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
              // A group's page only edits it.
              trailing: offersLogbookChanges
                  ? const Icon(Icons.chevron_right)
                  : null,
              onTap: offersLogbookChanges
                  ? () => context.push('$buddyGroupsLocation/${s.group.id}')
                  : null,
            ),
          for (final b in s.members)
            ListTile(
              leading: const Icon(Icons.person_outline),
              // With its suffix, as every buddy list shows it (#5795).
              title: Text(
                b.labelWithSuffix,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => context.push('/buddies/${b.id}'),
            ),
        ],
      ],
    );
  }
}
