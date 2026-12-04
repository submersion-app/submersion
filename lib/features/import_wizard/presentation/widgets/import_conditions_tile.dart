import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/features/data_quality/presentation/providers/quality_inbox_providers.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/features/weather/presentation/widgets/fetch_conditions_flow.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/tile_subtitle_action.dart';

/// The import summary's offer to fetch conditions for the dives it just
/// saved (#5336): "9 dives are missing conditions" with a Fetch action.
///
/// Shown only while at least one imported dive is logged, located and has an
/// empty weather field. The count is live, so a site match made from the
/// summary can raise it and a completed fetch hides the row. A count that is
/// still loading or failed shows nothing: the row is an offer, not a status.
class ImportConditionsTile extends ConsumerWidget {
  const ImportConditionsTile({super.key, required this.importedDiveIds});

  final List<String> importedDiveIds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(
      importedDivesMissingConditionsCountProvider(
        importedDivesFindingsKey(importedDiveIds),
      ),
    );
    // Only a current count: an error keeps the previous value on the state,
    // and a stale offer must not outlive a failed read.
    final count = state.hasError ? 0 : (state.value ?? 0);
    if (count == 0) return const SizedBox.shrink();
    final l10n = context.l10n;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.cloud_download_outlined),
      title: Text(l10n.importSummary_conditionsMissing(count)),
      // The action sits under the label, as on the data-quality row, so a
      // long translation keeps the label whole (issue #2717).
      subtitle: TileSubtitleAction(
        label: l10n.importSummary_fetchConditions,
        onPressed: () => logFailure(
          // Tapping the row is the request, so no second confirm. Scoped by
          // dive ids alone: an import can save to several profiles.
          showFetchConditionsFlow(
            context: context,
            service: ref.read(bulkConditionsServiceProvider),
            diveIds: importedDiveIds.toSet(),
            confirm: false,
          ),
          ImportConditionsTile,
          'fetch conditions for imported dives',
        ),
      ),
    );
  }
}
