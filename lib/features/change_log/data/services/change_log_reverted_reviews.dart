import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/change_log/domain/entities/change_log_revert_plan.dart';
import 'package:submersion/features/dive_log/data/repositories/safety_findings_repository.dart';

/// The rows a dive's safety review is graded from, besides the dive row:
/// its profile, the pressures and cylinders under it, and its events and
/// gas switches.
const Set<String> _gradedTables = {
  'dive_profile_series',
  'tank_pressure_series',
  'dive_tanks',
  'gas_switches',
  'dive_profile_events',
};

/// Drops the stored safety review of each dive whose graded rows a change
/// log revert wrote, so it recomputes on next view (issue #5518).
///
/// Undoing a re-parse or a resync puts an older profile back, and the
/// review on file was computed for the one it replaced. Its marker is a
/// device-written row no revert brings back, so a dropped one stays dropped
/// until the dive page recomputes it.
Future<void> clearRevertedReviews(
  AppDatabase db,
  SyncRepository sync,
  List<ChangeLogRevertItem> applied,
) async {
  final diveIds = {
    for (final item in applied)
      if (_gradedTables.contains(item.event.table) &&
          item.event.root.table == 'dives')
        item.event.root.id,
  };
  for (final diveId in diveIds) {
    await SafetyFindingsRepository.clearReviewForDive(db, sync, diveId);
  }
}
