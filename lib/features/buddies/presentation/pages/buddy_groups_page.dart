import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_group_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_groups_menu_item.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The diver's buddy groups (issue #5814): each with its dive centre, when
/// it is a shop's people, and how many buddies it holds. A tap opens the
/// group; the button makes a new one.
/// Room under the last group for the floating action button.
const double _listEndPadding = 80;

class BuddyGroupsPage extends ConsumerWidget {
  const BuddyGroupsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final groupsAsync = ref.watch(buddyGroupsProvider);
    final centers = {
      for (final c in ref.watch(allDiveCentersProvider).value ?? const [])
        c.id: c.name,
    };
    return Scaffold(
      appBar: AppBar(title: Text(l10n.buddies_groups_title)),
      floatingActionButton: FloatingActionButton(
        tooltip: l10n.buddies_groups_new,
        onPressed: () => context.push('$buddyGroupsLocation/new'),
        child: const Icon(Icons.add),
      ),
      body: groupsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) =>
            Center(child: Text('${l10n.common_label_error}: $error')),
        data: (groups) {
          if (groups.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(Spacing.s24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.groups_outlined,
                      size: 48,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: Spacing.s12),
                    Text(
                      l10n.buddies_groups_empty,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: Spacing.s8),
                    Text(
                      l10n.buddies_group_emptyHintGroups,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: _listEndPadding),
            itemCount: groups.length,
            itemBuilder: (context, index) {
              final group = groups[index];
              final count = l10n.buddies_list_count(group.memberIds.length);
              final center = centers[group.diveCenterId];
              return ListTile(
                leading: Icon(
                  group.isShop
                      ? Icons.storefront_outlined
                      : Icons.groups_outlined,
                ),
                title: Text(
                  group.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  center == null ? count : '$center · $count',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('$buddyGroupsLocation/${group.id}'),
              );
            },
          );
        },
      ),
    );
  }
}
