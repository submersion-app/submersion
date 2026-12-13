import 'package:flutter/foundation.dart';

import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';

/// Queues what is derived from the dives an import wrote (fire-and-forget):
/// the findings, sensor summary and derived metrics of each dive it
/// created, [importedIds], and of each existing dive it changed,
/// [updatedExistingIds]: one it consolidated a recording into, replaced a
/// source of, or corrected the time of. An existing dive already has a
/// summary and metrics, which a plain request leaves alone, so its refresh
/// is forced; a new dive has none yet.
///
/// [scheduleScan] stands in for the quality scan in tests.
void scheduleImportRefresh({
  required Iterable<String> importedIds,
  Iterable<String> updatedExistingIds = const [],
  @visibleForTesting
  void Function(Iterable<String> diveIds) scheduleScan = scheduleQualityScan,
}) {
  final imported = importedIds.toSet();
  final updated = updatedExistingIds.toSet().difference(imported);
  scheduleScan({...imported, ...updated});
  scheduleSensorSummaryRefresh(imported);
  scheduleDerivedMetricsRefresh(imported);
  if (updated.isEmpty) return;
  scheduleSensorSummaryRefresh(updated, force: true);
  scheduleDerivedMetricsRefresh(updated, force: true);
}
