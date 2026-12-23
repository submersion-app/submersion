import 'package:flutter/material.dart';

import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What a Select Buddies row shows beside the name: the last dive's date in
/// the Last Dive order (issue #6026), so it is plain why a buddy is on top,
/// and the dive count in the others. Nothing for a buddy with no dives.
class BuddyPickerRowStat extends ConsumerWidget {
  final BuddyWithDiveCount entry;
  final BuddySortField sortField;

  const BuddyPickerRowStat({
    super.key,
    required this.entry,
    required this.sortField,
  });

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
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: Spacing.s4),
      child: Text(
        text,
        semanticsLabel: semanticsLabel,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
