import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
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
import 'package:submersion/shared/widgets/master_detail/keyboard_nav_stops.dart';

/// Room under the last row for the list's floating action button, as the
/// flat buddy list leaves.
const double _listEndPadding = 80;

/// The Buddies list grouped by buddy group or by tag (issue #5814), with a
/// collapsible header per section like trips in the dive list.
///
/// A buddy in two groups appears under both. Each row's keyboard key is its
/// section key plus the buddy id, so keys stay unique; taps, selection and
/// the highlight still speak in buddy ids, through [tileBuilder], [onMove]
/// and [onActivate], so a buddy shown twice is one buddy. [tileBuilder] and
/// [onActivate] also get the row's section key, so a shift-click range can
/// follow the section the diver clicked in. Each header is a keyboard stop
/// too, as in the Sites list: Enter folds or opens it, Right opens it, and
/// Left folds the section the cursor is in.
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
    this.filtered = false,
  });

  /// Whether a query narrows the list: groups with no match are left out.
  final bool filtered;

  /// The buddies in the list's displayed order (favourites first).
  final List<BuddyWithDiveCount> sorted;
  final Widget Function(
    BuildContext context,
    BuddyWithDiveCount entry,
    String section,
  )
  tileBuilder;

  /// The highlighted or open buddy, whose first row the keyboard starts on.
  final String? currentBuddyId;
  final ValueChanged<String> onMove;
  final void Function(String buddyId, String section) onActivate;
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

  static String _sectionOf(String rowKey) => rowKey.split('\u0000').first;

  /// A header's keyboard stop: never a row key, which holds a NUL.
  static String _headerKey(String section) => 'header:$section';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final groupBy = ref.watch(buddyGroupByProvider);
    final groupsValue = ref.watch(buddyGroupsProvider).value;
    final groups = groupsValue ?? const <BuddyGroup>[];
    final membership =
        ref.watch(buddyGroupMembershipProvider).value ?? const {};
    final tagsValue = groupBy == BuddyGroupBy.tag
        ? ref.watch(tagsByItemProvider(TagScope.buddies)).value
        : null;
    final tags = tagsValue ?? const <String, List<Tag>>{};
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
      hideEmptyGroups: widget.filtered,
    );
    // The hint leads to where groups and tags are made.
    final showHint =
        offersLogbookChanges && _showsHint(groupBy, groupsValue, tagsValue);
    final navStops = KeyboardNavStops();
    String? header;
    for (final r in rows) {
      switch (r) {
        case BuddyListHeader(:final key):
          header = _headerKey(key);
          navStops.addHeader(header, key);
        case BuddyListEntry(:final rowKey):
          navStops.addRow(rowKey, header: header);
      }
    }
    final keys = navStops.keys;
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
      current = keys
          .where(
            (k) =>
                navStops.groupOfHeader(k) == null &&
                _buddyIdOf(k) == currentBuddyId,
          )
          .firstOrNull;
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
          // A header holds the cursor but opens no buddy.
          if (navStops.groupOfHeader(key) != null) return;
          _lastRowKey = key;
          widget.onMove(_buddyIdOf(key));
        },
        onActivate: (key) {
          if (navStops.groupOfHeader(key) case final section?) {
            toggle(section);
          } else {
            widget.onActivate(_buddyIdOf(key), _sectionOf(key));
          }
        },
        onExpand: (key) {
          final section = navStops.groupOfHeader(key);
          if (section != null && folded.contains(section)) toggle(section);
        },
        onCollapse: (key) {
          final header = navStops.headerFor(key);
          if (header == null) return null;
          final section = navStops.groupOfHeader(header)!;
          if (!folded.contains(section)) toggle(section);
          return header;
        },
        child: ListView.builder(
          controller: widget.controller,
          // A few buddies fit the screen, and could not be pulled to refresh.
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: _listEndPadding),
          itemCount: rows.length + (showHint ? 1 : 0),
          itemBuilder: (context, index) {
            if (showHint && index == 0) {
              return BuddyGroupEmptyHint(groupBy: groupBy);
            }
            final row = rows[index - (showHint ? 1 : 0)];
            return switch (row) {
              final BuddyListHeader h => KeyboardListItem(
                navigationKey: _headerKey(h.key),
                child: CollapsibleGroupHeader(
                  key: ValueKey('buddy-group-header-${h.key}'),
                  label: h.label,
                  countLabel: l10n.buddies_list_count(h.count),
                  isExpanded: !folded.contains(h.key),
                  isHeading: true,
                  onTap: () => toggle(h.key),
                  leading: _leading(context, h),
                ),
              ),
              final BuddyListEntry e => KeyboardListItem(
                navigationKey: e.rowKey,
                child: Listener(
                  onPointerDown: (_) => _lastRowKey = e.rowKey,
                  child: widget.tileBuilder(
                    context,
                    e.entry,
                    _sectionOf(e.rowKey),
                  ),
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

/// Whether the grouped list leads with the empty-state hint: only once
/// loaded, since a list still loading is not a list with none.
bool _showsHint(
  BuddyGroupBy groupBy,
  List<BuddyGroup>? groups,
  Map<String, List<Tag>>? tags,
) =>
    (groupBy == BuddyGroupBy.group && groups?.isEmpty == true) ||
    (groupBy == BuddyGroupBy.tag && tags?.isEmpty == true);

/// The grouped rows for [sorted] as the grouped list lays them out, read
/// once; null when the list is not grouped.
({List<BuddyListRow> rows, bool hint})? _groupedRowsFor(
  WidgetRef ref,
  List<BuddyWithDiveCount> sorted, {
  required bool filtered,
}) {
  final groupBy = ref.read(buddyGroupByProvider);
  if (groupBy == BuddyGroupBy.none) return null;
  final groups = ref.read(buddyGroupsProvider).value;
  final tags = groupBy == BuddyGroupBy.tag
      ? ref.read(tagsByItemProvider(TagScope.buddies)).value
      : null;
  final rows = buildGroupedBuddyRows(
    sorted: sorted,
    groupBy: groupBy,
    groups: groups ?? const [],
    membership: ref.read(buddyGroupMembershipProvider).value ?? const {},
    tagsByBuddy: tags ?? const {},
    folded: ref.read(buddyFoldedGroupsProvider),
    noneLabel: '',
    hideEmptyGroups: filtered,
  );
  return (rows: rows, hint: _showsHint(groupBy, groups, tags));
}

/// The buddy ids in the order the grouped list shows them, each once
/// (folded rows left out); null when not grouped. A shift-click range
/// follows this order, as the diver sees it. A buddy shown twice sits at
/// its row in [preferSection], the section the diver clicked in, when it
/// has one there, else at its first row: a range inside one section then
/// stays inside it.
List<String>? groupedVisibleOrder(
  WidgetRef ref,
  List<BuddyWithDiveCount> sorted, {
  bool filtered = false,
  String? preferSection,
}) {
  final grouped = _groupedRowsFor(ref, sorted, filtered: filtered);
  if (grouped == null) return null;
  final position = <String, int>{};
  for (var i = 0; i < grouped.rows.length; i++) {
    final row = grouped.rows[i];
    if (row is! BuddyListEntry) continue;
    final id = row.entry.buddy.id;
    final preferred =
        preferSection != null && row.rowKey.startsWith('$preferSection\u0000');
    if (preferred || !position.containsKey(id)) position[id] = i;
  }
  return position.keys.toList()
    ..sort((a, b) => position[a]!.compareTo(position[b]!));
}

/// Where [buddyId] sits in the grouped list built from [sorted], as the
/// grouped list itself lays it out (issue #5814): its first showing row's
/// index and the row count, the hint row counted. Null when the list is not
/// grouped or the buddy does not show, so the caller falls back to the flat
/// index.
({int index, int count})? groupedScrollTarget(
  WidgetRef ref,
  List<BuddyWithDiveCount> sorted,
  String buddyId, {
  bool filtered = false,
}) {
  final grouped = _groupedRowsFor(ref, sorted, filtered: filtered);
  if (grouped == null) return null;
  final index = groupedRowIndexOf(grouped.rows, buddyId);
  if (index < 0) return null;
  final offset = grouped.hint ? 1 : 0;
  return (index: index + offset, count: grouped.rows.length + offset);
}
