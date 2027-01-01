import 'package:flutter/material.dart';

import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/constants/sort_options_display.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_group_by_selector.dart';
import 'package:submersion/features/settings/presentation/providers/list_arrangement_writes.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/sort_bottom_sheet.dart';

/// Opens the Buddies sort sheet, shared by the list's app bars and table
/// mode. [includeGroupBySelector] is false for table mode, which stays
/// ungrouped as the Sites table does (issue #5814).
void showBuddySortSheet(
  BuildContext context,
  WidgetRef ref, {
  bool includeGroupBySelector = true,
}) {
  final sort = ref.read(buddySortProvider);
  showSortBottomSheet<BuddySortField>(
    context: context,
    title: context.l10n.buddies_action_sortTitle,
    currentField: sort.field,
    currentDirection: sort.direction,
    fields: BuddySortField.values,
    getFieldDisplayName: (field) => field.localizedName(context.l10n),
    getFieldIcon: (field) => field.icon,
    onSortChanged: (field, direction) {
      ref
          .read(settingsProvider.notifier)
          .setBuddySort(SortState(field: field, direction: direction));
    },
    footer: includeGroupBySelector ? const BuddyGroupBySelector() : null,
  );
}
