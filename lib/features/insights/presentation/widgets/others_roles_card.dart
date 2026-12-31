import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/dive_role_display.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/insights/domain/others_roles.dart';
import 'package:submersion/features/insights/presentation/providers/others_roles_providers.dart';
import 'package:submersion/features/insights/presentation/widgets/distribution_bar_row.dart';
import 'package:submersion/features/insights/presentation/widgets/stat_section_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The roles the other people on a dive held (issue #5581): one bar per
/// role, in the diver's own role order, for the dives on which someone held
/// it, with how many different people did. A tap lists those people.
class OthersRolesCard extends ConsumerWidget {
  const OthersRolesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // `value`, not `valueOrNull`: a dive_roles write reloads the map, and
    // the bars keep their names until the new one lands.
    final roles = ref.watch(diveRoleMapProvider);
    final rolesById = roles.value ?? const <String, DiveRole>{};
    final ranks = ref.watch(diveRoleRanksProvider);
    // Until the roles' first load the bars wait, so none shows a raw id; a
    // failed load still draws them, under synthetic names.
    final namesPending = roles.isLoading && !roles.hasValue;
    const loading = SizedBox(
      height: 120,
      child: Center(child: CircularProgressIndicator()),
    );
    String labelFor(String roleId) =>
        (rolesById[roleId] ?? DiveRole.synthetic(roleId)).localizedName(l10n);

    return StatSectionCard(
      title: l10n.insights_social_othersRoles_title,
      subtitle: l10n.insights_social_othersRoles_subtitle,
      child: ref
          .watch(othersRoleStatsProvider)
          .when(
            data: (stats) {
              if (stats.isEmpty) {
                return StatEmptyState(
                  icon: Icons.groups_outlined,
                  message: l10n.insights_social_othersRoles_empty,
                );
              }
              if (namesPending) return loading;
              final ordered = othersRolesInDiverOrder(stats, ranks);
              final maxCount = ordered
                  .map((s) => s.diveCount)
                  .reduce((a, b) => a > b ? a : b);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, stat) in ordered.indexed)
                    DistributionBarRow(
                      label: labelFor(stat.roleId),
                      count: stat.diveCount,
                      totalDurationSeconds: null,
                      // The people count gets its own line: beside the
                      // dive count it would be cut off on a phone.
                      trailingText: l10n.insights_filterBar_diveCount(
                        stat.diveCount,
                      ),
                      secondLine: l10n.insights_social_othersRoles_people(
                        stat.people.length,
                      ),
                      color:
                          kDistributionBarColors[index %
                              kDistributionBarColors.length],
                      fraction: stat.diveCount / maxCount,
                      fillKey: ValueKey('others-role-bar-fill-${stat.roleId}'),
                      onTap: () => showOthersRolePeopleSheet(
                        context,
                        title: labelFor(stat.roleId),
                        people: stat.people,
                      ),
                    ),
                ],
              );
            },
            loading: () => loading,
            error: (_, _) => StatEmptyState(
              icon: Icons.error_outline,
              message: l10n.insights_social_othersRoles_error,
            ),
          ),
    );
  }
}

/// [stats] in the diver's role order: by each role's rank in [ranks], a
/// role missing from it (not loaded yet) after every known one, ties by id.
List<OthersRoleStat> othersRolesInDiverOrder(
  List<OthersRoleStat> stats,
  Map<String, int> ranks,
) {
  final unranked = ranks.length;
  return [...stats]..sort((a, b) {
    final byRank = (ranks[a.roleId] ?? unranked).compareTo(
      ranks[b.roleId] ?? unranked,
    );
    return byRank != 0 ? byRank : a.roleId.compareTo(b.roleId);
  });
}

/// The people who held a role, most dives first, each opening their buddy
/// page.
Future<void> showOthersRolePeopleSheet(
  BuildContext context, {
  required String title,
  required List<OthersRolePerson> people,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (sheetContext) => OthersRolePeopleSheet(
    title: title,
    people: people,
    onOpen: (buddyId) {
      Navigator.of(sheetContext).pop();
      context.push('/buddies/$buddyId');
    },
  ),
);

/// The body of [showOthersRolePeopleSheet].
class OthersRolePeopleSheet extends StatelessWidget {
  const OthersRolePeopleSheet({
    super.key,
    required this.title,
    required this.people,
    required this.onOpen,
  });

  final String title;
  final List<OthersRolePerson> people;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.7,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.s16,
              0,
              Spacing.s16,
              Spacing.s8,
            ),
            child: Text(
              '$title · ${l10n.insights_social_othersRoles_people(people.length)}',
              style: theme.textTheme.titleMedium,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: people.length,
              itemBuilder: (_, index) {
                final person = people[index];
                return ListTile(
                  key: ValueKey('others-role-person-${person.buddyId}'),
                  title: Text(
                    person.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.insights_social_othersRoles_dives(
                          person.diveCount,
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const Icon(Icons.chevron_right, size: 20),
                    ],
                  ),
                  onTap: () => onOpen(person.buddyId),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
