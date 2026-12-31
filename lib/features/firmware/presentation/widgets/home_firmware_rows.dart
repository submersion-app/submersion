import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/dashboard/presentation/widgets/home_charts.dart';
import 'package:submersion/features/firmware/presentation/providers/firmware_status_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Firmware updates in the home dashboard's gear service panel (issue
/// #5104): up to [limit] rows, each opening its item, then a count of the
/// rest. One widget per line, for a list that shows each row whole or not
/// at all (`HomeWholeRows`, issue #5622): as one block, the updates that
/// fit vanished with the ones that did not.
/// Each line ends in a [HomeBarRow]'s bottom padding, the count of the rest
/// included, so the list can treat every row alike.
List<Widget> homeFirmwareRowList(
  BuildContext context, {
  required List<FirmwareUpdateEntry> updates,
  required int limit,
}) {
  final l10n = context.l10n;
  final shown = updates.take(limit < 0 ? 0 : limit).toList();
  final rest = updates.length - shown.length;
  final theme = Theme.of(context);
  return [
    for (final u in shown)
      InkWell(
        key: ValueKey('home-firmware-${u.item.id}'),
        onTap: () => context.push('/equipment/${u.item.id}'),
        child: HomeBarRow(
          label: u.item.name,
          value: l10n.firmware_home_version(u.status.latest.version),
          fraction: null,
        ),
      ),
    if (rest > 0)
      Padding(
        padding: const EdgeInsets.only(bottom: HomeBarRow.bottomPadding),
        child: Text(
          l10n.firmware_home_more(rest),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
  ];
}
