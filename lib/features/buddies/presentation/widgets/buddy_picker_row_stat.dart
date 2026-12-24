import 'package:flutter/material.dart';

import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What a Select Buddies row shows beside the name: the last dive's date in
/// the Last Dive order (issue #6026), so it is plain why a buddy is on top,
/// and the dive count in the others. Nothing for a buddy with no dives.
///
/// The date goes under the name instead where [isBelowName] says so.
class BuddyPickerRowStat extends ConsumerWidget {
  final BuddyWithDiveCount entry;
  final BuddySortField sortField;

  const BuddyPickerRowStat({
    super.key,
    required this.entry,
    required this.sortField,
  });

  /// The narrowest screen, at normal text size, that fits a date beside the
  /// name.
  static const double _minWidthBeside = 300;

  /// Whether [entry] has anything to show: a buddy with no dives has not, and
  /// its row keeps the room for the name.
  static bool hasStat({
    required BuddyWithDiveCount entry,
    required BuddySortField sortField,
  }) => sortField == BuddySortField.lastDive
      ? entry.lastDiveAt != null
      : entry.diveCount > 0;

  /// Whether [entry]'s row has its date under the name: on a phone with
  /// large text, a date beside it leaves the name a letter or two per line.
  /// A dive count is short enough to stay beside it.
  static bool isBelowName(
    BuildContext context, {
    required BuddyWithDiveCount entry,
    required BuddySortField sortField,
  }) {
    if (sortField != BuddySortField.lastDive ||
        !hasStat(entry: entry, sortField: sortField)) {
      return false;
    }
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    return MediaQuery.sizeOf(context).width / textScale < _minWidthBeside;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final String text;
    String? semanticsLabel;
    if (sortField == BuddySortField.lastDive) {
      final lastDive = entry.lastDiveAt;
      if (lastDive == null) return const SizedBox.shrink();
      text = ref.watch(unitFormatterProvider).formatDate(lastDive);
      semanticsLabel = '${l10n.buddies_stat_lastDive}: $text';
    } else {
      if (entry.diveCount == 0) return const SizedBox.shrink();
      text = l10n.buddies_label_diveCount(entry.diveCount);
    }

    final theme = Theme.of(context);
    return Text(
      text,
      semanticsLabel: semanticsLabel,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}
