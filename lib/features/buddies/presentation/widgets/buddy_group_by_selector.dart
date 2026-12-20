import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/buddies/domain/services/buddy_list_grouping.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_grouping_providers.dart';
import 'package:submersion/features/buddies/presentation/utils/buddy_group_by_display.dart';
import 'package:submersion/features/settings/presentation/providers/list_arrangement_writes.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Buddies sort sheet's "Group by" control (issue #5814), a port of the
/// certification list's. Choosing closes the sheet, as choosing a sort
/// field does.
class BuddyGroupBySelector extends ConsumerWidget {
  const BuddyGroupBySelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s12,
        Spacing.s16,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.buddies_list_groupBy,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          RadioGroup<BuddyGroupBy>(
            groupValue: ref.watch(buddyGroupByProvider),
            onChanged: (value) {
              if (value == null) return;
              ref.read(settingsProvider.notifier).setBuddyGroupBy(value);
              Navigator.of(context).pop();
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final option in BuddyGroupBy.values)
                  RadioListTile<BuddyGroupBy>(
                    value: option,
                    title: Text(option.localizedName(l10n)),
                    contentPadding: EdgeInsets.zero,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
