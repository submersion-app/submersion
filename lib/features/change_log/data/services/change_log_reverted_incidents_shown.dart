import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/change_log/domain/entities/change_log_revert_plan.dart';
import 'package:submersion/features/settings/data/repositories/dive_incidents_shown_store.dart';

/// The `diver_settings` rows whose dive page section list a revert wrote:
/// the column put back, or the whole row restored.
Set<String> revertedSectionListRows(List<ChangeLogRevertItem> applied) => {
  for (final item in applied)
    if (item.event.table == 'diver_settings' &&
        (item.column == 'dive_detail_sections' || item.restoresRecord))
      item.event.recordId,
};

final _log = LoggerService.forClass(DiveIncidentsShownStore);

/// Records the Near-misses choice of each section list [applied] wrote back
/// into the key that keeps it (see [DiveIncidentsShownStore]).
///
/// A revert writes the list straight to its row, past the repository that
/// records the choice on a save. A list it puts back from before the
/// section existed has no Near-misses entry, and the key, read for such a
/// list, would otherwise keep the section on that the revert took off.
/// Runs after the commit; a failure is logged, as the revert has landed.
Future<void> recordRevertedIncidentsShown(
  AppDatabase db,
  List<ChangeLogRevertItem> applied,
) async {
  final rowIds = revertedSectionListRows(applied);
  if (rowIds.isEmpty) return;
  try {
    await recordIncidentsShownOf(db, rowIds);
  } catch (e, stackTrace) {
    _log.error(
      'Failed to record the reverted Near-misses choices',
      error: e,
      stackTrace: stackTrace,
    );
  }
}

/// Records the Near-misses choice of the section list in each of the
/// `diver_settings` rows [settingsRowIds] into the key.
Future<void> recordIncidentsShownOf(
  AppDatabase db,
  Set<String> settingsRowIds,
) async {
  if (settingsRowIds.isEmpty) return;
  final table = db.diverSettings;
  final rows =
      await (db.selectOnly(table)
            ..addColumns([table.diverId, table.diveDetailSections])
            ..where(table.id.isIn(settingsRowIds)))
          .get();
  final shown = DiveIncidentsShownStore();
  for (final row in rows) {
    await shown.record(
      row.read(table.diverId)!,
      DiveDetailSectionConfig.sectionsFromJson(
        row.read(table.diveDetailSections),
      ),
    );
  }
}
