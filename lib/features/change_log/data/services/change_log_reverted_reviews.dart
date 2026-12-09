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

/// The `dives` columns a safety review is graded from: the clock and
/// summary a re-parse or resync rewrites, the deco model and its gradient
/// factors, the dive mode and its rebreather settings, the surface and
/// water the oxygen findings read, and the diver and site the residual
/// tissue load and altitude come from. A revert of any other field, such as
/// the notes, leaves a valid review alone.
const Set<String> changeLogGradedDiveColumns = {
  'diver_id',
  'site_id',
  'dive_date_time',
  'entry_time',
  'exit_time',
  'runtime',
  'bottom_time',
  'max_depth',
  'avg_depth',
  'water_type',
  'altitude',
  'surface_pressure',
  'gradient_factor_low',
  'gradient_factor_high',
  'deco_algorithm',
  'deco_conservatism',
  'computer_tissue_json',
  'dive_mode',
  'cns_start',
  'setpoint_low',
  'setpoint_high',
  'setpoint_deco',
  'scr_type',
  'scr_injection_rate',
  'scr_addition_ratio',
  'scr_orifice_size',
  'assumed_vo2',
  'diluent_o2',
  'diluent_he',
};

/// Drops the stored safety review of each dive whose graded rows or columns
/// a change log revert wrote, so it recomputes on next view (issue #5518).
///
/// Undoing a re-parse or a resync puts an older profile or dive summary
/// back, and the review on file was computed for the one it replaced. Its
/// marker is a device-written row no revert brings back, so a dropped one
/// stays dropped until the dive page recomputes it.
Future<void> clearRevertedReviews(
  AppDatabase db,
  SyncRepository sync,
  List<ChangeLogRevertItem> applied,
) async {
  final diveIds = {
    for (final item in applied)
      if (item.event.root.table == 'dives' && _graded(item)) item.event.root.id,
  };
  for (final diveId in diveIds) {
    await SafetyFindingsRepository.clearReviewForDive(db, sync, diveId);
  }
}

bool _graded(ChangeLogRevertItem item) {
  final table = item.event.table;
  if (_gradedTables.contains(table)) return true;
  return table == 'dives' &&
      item.column != null &&
      changeLogGradedDiveColumns.contains(item.column);
}
