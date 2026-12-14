import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/checklists/domain/entities/trip_checklist_item.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A single checklist row: checkbox, title, optional due chip. Tap to edit;
/// deleting is the section editor's job (its delete button, or the row's
/// menu on a narrow screen), not this tile's.
class ChecklistItemTile extends ConsumerWidget {
  final TripChecklistItem item;

  /// Whether overdue styling applies (false for past trips - they never nag).
  final bool showOverdue;

  /// Ticks or unticks the item; null shows the tick without changing it.
  final ValueChanged<bool>? onToggle;
  final VoidCallback? onEdit;

  const ChecklistItemTile({
    super.key,
    required this.item,
    required this.showOverdue,
    this.onToggle,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final isOverdue = showOverdue && item.isOverdue(DateTime.now());
    final due = item.dueDate;
    final packingStatus = item.equipmentId == null
        ? null
        : item.isDone
        ? context.l10n.checklists_packed
        : context.l10n.checklists_toPack;

    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.only(left: 4, right: 0),
      leading: Checkbox(
        value: item.isDone,
        onChanged: switch (onToggle) {
          final toggle? => (value) => toggle(value ?? false),
          null => null,
        },
      ),
      title: Text(
        item.title,
        style: item.isDone
            ? theme.textTheme.bodyMedium?.copyWith(
                decoration: TextDecoration.lineThrough,
                color: theme.colorScheme.onSurfaceVariant,
              )
            : theme.textTheme.bodyMedium,
      ),
      isThreeLine:
          [
            item.notes.isNotEmpty,
            due != null,
            packingStatus != null,
          ].where((hasLine) => hasLine).length >
          1,
      // The due chip sits under the title rather than in trailing: a ListTile
      // measures trailing before the title, so a text-bearing chip there
      // squeezes the title to one fragment per line on a phone or in a
      // longer translation (issue #2717).
      subtitle: item.notes.isEmpty && due == null && packingStatus == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (packingStatus != null) Text(packingStatus),
                if (item.notes.isNotEmpty)
                  Text(
                    item.notes,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (due != null)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    label: Text(
                      isOverdue
                          ? context.l10n.checklists_item_overdue
                          : units.formatMonthDay(due),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: isOverdue
                            ? theme.colorScheme.onErrorContainer
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    backgroundColor: isOverdue
                        ? theme.colorScheme.errorContainer
                        : theme.colorScheme.surfaceContainerHighest,
                    side: BorderSide.none,
                  ),
              ],
            ),
      onTap: onEdit,
    );
  }
}
