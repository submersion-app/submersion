import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_computer/domain/services/computer_item_merge_rules.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/dive_computer_merge_actions.dart';
import 'package:submersion/features/equipment/presentation/providers/device_item_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/bulk_action.dart';

/// The Equipment list's Merge (issue #5840): the diver sees duplicate dive
/// computers here, one added by hand and one downloaded, so they merge
/// them here. Enabled when two or more items are checked and every one is
/// a Dive Computer that qualifies ([computerItemQualifies]); [computerItems]
/// are the diver's Dive Computer items with the registrations behind them.
BulkAction equipmentMergeAction({
  required BuildContext context,
  required WidgetRef ref,
  required List<ComputerItem> computerItems,
  required String? activeDiverId,
  required Set<String> Function() selectedIds,
}) {
  final byId = {for (final entry in computerItems) entry.item.id: entry};

  bool qualifies(String id) {
    final entry = byId[id];
    return entry != null &&
        computerItemQualifies(
          item: entry.item,
          hasRegistration: entry.computers.isNotEmpty,
          activeDiverId: activeDiverId,
        );
  }

  return BulkAction(
    id: 'merge',
    icon: Icons.merge_type,
    label: context.l10n.diveComputer_list_selection_mergeTooltip,
    minCount: 2,
    isEnabled: (ids) => ids.every(qualifies),
    onInvoke: () async {
      final ids = selectedIds();
      final items = [
        for (final entry in computerItems)
          if (ids.contains(entry.item.id)) entry,
      ];
      if (items.length < 2) return BulkActionOutcome.cancelled;
      final merged = await mergeComputerItems(context, ref, items);
      return merged ? BulkActionOutcome.completed : BulkActionOutcome.cancelled;
    },
  );
}
