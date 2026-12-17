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
/// Room under the last row for the list's floating action button, as the
/// flat buddy list leaves.
const double _listEndPadding = 80;

class BuddyGroupedList extends ConsumerStatefulWidget {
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

  @override
  ConsumerState<BuddyGroupedList> createState() => _BuddyGroupedListState();
}

class _BuddyGroupedListState extends ConsumerState<BuddyGroupedList> {
  /// The row the keyboard or a tap last landed on. A buddy shown twice has
  /// two rows; the cursor stays on this one rather than jumping back to the
  /// buddy's first, which would trap it between the two.
  String? _lastRowKey;

  static String _buddyIdOf(String rowKey) => rowKey.split('\u0000').last;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final groupBy = ref.watch(buddyGroupByProvider);
    final groups = ref.watch(buddyGroupsProvider).value ?? const [];
    final membership =
        ref.watch(buddyGroupMembershipProvider).value ?? const {};
    final tagsValue = groupBy == BuddyGroupBy.tag
        ? ref.watch(tagsByItemProvider(TagScope.buddies)).value
        : null;
    final tags = tagsValue ?? const <String, List<Tag>>{};
    final groupsValue = ref.watch(buddyGroupsProvider).value;
    final folded = ref.watch(buddyFoldedGroupsProvider);
    final rows = buildGroupedBuddyRows(
      sorted: widget.sorted,
      groupBy: groupBy,
      groups: groups,
      membership: membership,
      tagsByBuddy: tags,
      folded: folded,
      noneLabel: groupBy == BuddyGroupBy.tag
          ? l10n.buddies_group_noTags
          : l10n.buddies_group_noGroup,
    );
    // Only once loaded: a list still loading is not a list with none.
    final showHint =
        (groupBy == BuddyGroupBy.group && groupsValue?.isEmpty == true) ||
        (groupBy == BuddyGroupBy.tag && tagsValue?.isEmpty == true);
    final keys = [
      for (final r in rows)
        if (r is BuddyListEntry) r.rowKey,
    ];
    final currentBuddyId = widget.currentBuddyId;
    final last = _lastRowKey;
    final String? current;
    if (currentBuddyId == null) {
      current = null;
    } else if (last != null &&
        _buddyIdOf(last) == currentBuddyId &&
        keys.contains(last)) {
      current = last;
    } else {
      current = keys.where((k) => _buddyIdOf(k) == currentBuddyId).firstOrNull;
    }

    void toggle(String key) {
      final notifier = ref.read(buddyFoldedGroupsProvider.notifier);
      final next = {...notifier.state};
      if (!next.remove(key)) next.add(key);
      notifier.state = next;
    }

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: KeyboardListNavigator(
        keys: keys,
        currentKey: current,
        onMove: (key) {
          _lastRowKey = key;
          widget.onMove(_buddyIdOf(key));
        },
        onActivate: (key) => widget.onActivate(_buddyIdOf(key)),
        child: ListView.builder(
          controller: widget.controller,
          padding: const EdgeInsets.only(bottom: _listEndPadding),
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
                child: Listener(
                  onPointerDown: (_) => _lastRowKey = e.rowKey,
                  child: widget.tileBuilder(context, e.entry),
                ),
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

/// Where [buddyId] sits in the grouped list built from [sorted], as the
/// grouped list itself lays it out (issue #5814): its first showing row's
/// index and the row count, the hint row counted. Null when the list is not
/// grouped or the buddy does not show, so the caller falls back to the flat
/// index.
({int index, int count})? groupedScrollTarget(
  WidgetRef ref,
  List<BuddyWithDiveCount> sorted,
  String buddyId,
) {
  final groupBy = ref.read(buddyGroupByProvider);
  if (groupBy == BuddyGroupBy.none) return null;
  final groups = ref.read(buddyGroupsProvider).value ?? const [];
  final tags = groupBy == BuddyGroupBy.tag
      ? ref.read(tagsByItemProvider(TagScope.buddies)).value ??
            const <String, List<Tag>>{}
      : const <String, List<Tag>>{};
  final rows = buildGroupedBuddyRows(
    sorted: sorted,
    groupBy: groupBy,
    groups: groups,
    membership: ref.read(buddyGroupMembershipProvider).value ?? const {},
    tagsByBuddy: tags,
    folded: ref.read(buddyFoldedGroupsProvider),
    noneLabel: '',
  );
  final index = groupedRowIndexOf(rows, buddyId);
  if (index < 0) return null;
  final hint =
      (groupBy == BuddyGroupBy.group && groups.isEmpty) ||
      (groupBy == BuddyGroupBy.tag && tags.isEmpty);
  final offset = hint ? 1 : 0;
  return (index: index + offset, count: rows.length + offset);
}
