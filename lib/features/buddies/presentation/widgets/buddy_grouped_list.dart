import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/features/buddies/domain/services/buddy_list_grouping.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_group_providers.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_grouping_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_group_empty_hint.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/domain/tag_palette.dart';
import 'package:submersion/features/tags/presentation/providers/tag_link_providers.dart';
import 'package:submersion/features/tags/presentation/tag_chip_colors.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/collapsible_group_header.dart';
import 'package:submersion/shared/widgets/master_detail/keyboard_list_navigator.dart';

/// The Buddies list grouped by buddy group or by tag (issue #5814), with a
/// collapsible header per section like trips in the dive list.
///
/// A buddy in two groups appears under both. Each row's keyboard key is its
/// section key plus the buddy id, so keys stay unique; taps, selection and
/// the highlight still speak in buddy ids, through [tileBuilder], [onMove]
/// and [onActivate], so a buddy shown twice is one buddy.
class BuddyGroupedList extends ConsumerWidget {
  const BuddyGroupedList({
    super.key,
    required this.sorted,
    required this.tileBuilder,
    required this.currentBuddyId,
    required this.onMove,
    required this.onActivate,
    required this.onRefresh,
    this.controller,
  });

  /// The buddies in the list's displayed order (favourites first).
  final List<BuddyWithDiveCount> sorted;
  final Widget Function(BuildContext context, BuddyWithDiveCount entry)
  tileBuilder;

  /// The highlighted or open buddy, whose first row the keyboard starts on.
  final String? currentBuddyId;
  final ValueChanged<String> onMove;
  final ValueChanged<String> onActivate;
  final Future<void> Function() onRefresh;
  final ScrollController? controller;

  static String _buddyIdOf(String rowKey) => rowKey.split('\u0000').last;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final groupBy = ref.watch(buddyGroupByProvider);
    final groups = ref.watch(buddyGroupsProvider).value ?? const [];
    final membership =
        ref.watch(buddyGroupMembershipProvider).value ?? const {};
    final tags = groupBy == BuddyGroupBy.tag
        ? ref.watch(tagsByItemProvider(TagScope.buddies)).value ??
              const <String, List<Tag>>{}
        : const <String, List<Tag>>{};
    final folded = ref.watch(buddyFoldedGroupsProvider);
    final rows = buildGroupedBuddyRows(
      sorted: sorted,
      groupBy: groupBy,
      groups: groups,
      membership: membership,
      tagsByBuddy: tags,
      folded: folded,
      noneLabel: groupBy == BuddyGroupBy.tag
          ? l10n.buddies_group_noTags
          : l10n.buddies_group_noGroup,
    );
    final showHint =
        (groupBy == BuddyGroupBy.group && groups.isEmpty) ||
        (groupBy == BuddyGroupBy.tag && tags.isEmpty);
    final keys = [
      for (final r in rows)
        if (r is BuddyListEntry) r.rowKey,
    ];
    final current = currentBuddyId == null
        ? null
        : keys.where((k) => _buddyIdOf(k) == currentBuddyId).firstOrNull;

    void toggle(String key) {
      final notifier = ref.read(buddyFoldedGroupsProvider.notifier);
      final next = {...notifier.state};
      if (!next.remove(key)) next.add(key);
      notifier.state = next;
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: KeyboardListNavigator(
        keys: keys,
        currentKey: current,
        onMove: (key) => onMove(_buddyIdOf(key)),
        onActivate: (key) => onActivate(_buddyIdOf(key)),
        child: ListView.builder(
          controller: controller,
          padding: const EdgeInsets.only(bottom: 80),
          itemCount: rows.length + (showHint ? 1 : 0),
          itemBuilder: (context, index) {
            if (showHint && index == 0) {
              return BuddyGroupEmptyHint(groupBy: groupBy);
            }
            final row = rows[index - (showHint ? 1 : 0)];
            return switch (row) {
              final BuddyListHeader h => CollapsibleGroupHeader(
                key: ValueKey('buddy-group-header-${h.key}'),
                label: h.label,
                countLabel: l10n.buddies_list_count(h.count),
                isExpanded: !folded.contains(h.key),
                isHeading: true,
                onTap: () => toggle(h.key),
                leading: _leading(context, h),
              ),
              final BuddyListEntry e => KeyboardListItem(
                navigationKey: e.rowKey,
                child: tileBuilder(context, e.entry),
              ),
            };
          },
        ),
      ),
    );
  }

  Widget? _leading(BuildContext context, BuddyListHeader h) {
    if (h.isShop) {
      return Icon(
        Icons.storefront_outlined,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      );
    }
    if (h.colorHex != null) {
      return Icon(
        Icons.label_outline,
        color: tagChipColors(context, drawnTagColor(h.colorHex)).border,
      );
    }
    return null;
  }
}
