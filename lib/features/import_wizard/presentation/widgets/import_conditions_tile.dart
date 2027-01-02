import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/features/data_quality/presentation/providers/quality_inbox_providers.dart';
import 'package:submersion/features/import_wizard/domain/models/diver_import_outcome.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/features/weather/presentation/widgets/fetch_conditions_flow.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/bulk_action.dart';
import 'package:submersion/shared/widgets/tile_subtitle_action.dart';

/// The import summary's offer to fetch conditions for the dives it just
/// saved (#5336): "9 dives are missing conditions" with a Fetch action.
///
/// Shown only while at least one of [importedDiveIds] is logged, located and
/// has an empty weather field. The count is live, so a site match made from
/// the summary can raise it. A count that is still loading or failed shows
/// nothing: the row is an offer, not a status. Once a run from the row has
/// completed the row is gone for good: dives the archive had nothing for stay
/// counted, and offering the same run again would only repeat it.
class ImportConditionsTile extends ConsumerStatefulWidget {
  const ImportConditionsTile({super.key, required this.importedDiveIds});

  /// The tile for a finished import, over [conditionsDiveIds] of its pieces.
  /// Renders nothing for an import that saved no dives.
  ImportConditionsTile.forImport({
    super.key,
    required List<String> importedDiveIds,
    required List<DiverImportOutcome> diverOutcomes,
    required Iterable<String> filledDiveIds,
    Set<String> undatedDiveIds = const {},
  }) : importedDiveIds = conditionsDiveIds(
         importedDiveIds: importedDiveIds,
         diverOutcomes: diverOutcomes,
         filledDiveIds: filledDiveIds,
         undatedDiveIds: undatedDiveIds,
       );

  /// The dives to count and fill; [forImport] builds them with
  /// [conditionsDiveIds].
  final List<String> importedDiveIds;

  @override
  ConsumerState<ImportConditionsTile> createState() =>
      _ImportConditionsTileState();
}

class _ImportConditionsTileState extends ConsumerState<ImportConditionsTile> {
  bool _ran = false;

  Future<void> _fetch() async {
    // Tapping the row is the request, so no second confirm. Scoped by dive
    // ids alone: an import can save to several profiles.
    final outcome = await showFetchConditionsFlow(
      context: context,
      service: ref.read(bulkConditionsServiceProvider),
      diveIds: widget.importedDiveIds.toSet(),
      confirm: false,
    );
    if (outcome == BulkActionOutcome.completed && mounted) {
      setState(() => _ran = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ran || widget.importedDiveIds.isEmpty) return const SizedBox.shrink();
    final state = ref.watch(
      importedDivesMissingConditionsCountProvider(
        importedDivesFindingsKey(widget.importedDiveIds),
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
          _fetch(),
          ImportConditionsTile,
          'fetch conditions for imported dives',
        ),
      ),
    );
  }
}

/// The dives [ImportConditionsTile] offers to fill: every dive the import
/// saved as new, in whichever profile ([importedDiveIds] holds only the
/// active profile's; a download filed under another profile reports its
/// dives through [diverOutcomes] alone), plus the planned dives it filled,
/// which are logged dives now and as likely to lack weather. Without the
/// [undatedDiveIds]: filed at the moment of the download, they would get the
/// weather of that moment (issue #6272). In first-seen order, each once.
List<String> conditionsDiveIds({
  required List<String> importedDiveIds,
  required List<DiverImportOutcome> diverOutcomes,
  required Iterable<String> filledDiveIds,
  Set<String> undatedDiveIds = const {},
}) => {
  ...importedDiveIds,
  for (final outcome in diverOutcomes) ...outcome.diveIds,
  ...filledDiveIds,
}.difference(undatedDiveIds).toList();
