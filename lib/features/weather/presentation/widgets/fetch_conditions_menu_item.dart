import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/features/weather/presentation/widgets/fetch_conditions_flow.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The menu value every dive list overflow menu uses for
/// [fetchConditionsMenuItem].
const String fetchConditionsMenuValue = 'fetch_conditions';

/// "Fetch Conditions for All Dives", shared by the overflow menu of every
/// dive list view (Detailed, Compact and Table, on phone and desktop) so the
/// entry cannot go missing from one of them again (#5336). [iconSize] follows
/// the menu's other rows: the desktop menus use 20, the phone app bar the
/// default.
PopupMenuItem<String> fetchConditionsMenuItem(
  BuildContext context, {
  double? iconSize,
}) => PopupMenuItem(
  value: fetchConditionsMenuValue,
  child: Row(
    children: [
      Icon(Icons.cloud_download_outlined, size: iconSize),
      const SizedBox(width: Spacing.s12),
      Flexible(child: Text(context.l10n.diveLog_listPage_menuFetchConditions)),
    ],
  ),
);

/// Backfills missing conditions across the current diver's logbook: the
/// action behind [fetchConditionsMenuItem]. The list refreshes on its own,
/// since the fill writes through Drift and the dive streams tick.
Future<void> fetchConditionsForLogbook(
  BuildContext context,
  WidgetRef ref,
) async {
  final service = ref.read(bulkConditionsServiceProvider);
  final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
  if (!context.mounted) return;
  await showFetchConditionsFlow(
    context: context,
    service: service,
    diverId: diverId,
  );
}
