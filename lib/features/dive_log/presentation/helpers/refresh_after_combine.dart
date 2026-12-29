import 'package:flutter/foundation.dart';

import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';

/// Recomputes what is derived from the dives a combine, or its Undo, has
/// just changed: the [originalIds], which a combine deletes and an Undo
/// brings back, and [mergedId], which a combine creates and an Undo
/// deletes. Each gets its findings, sensor summary and derived metrics
/// again, so the merged dive is scanned (not only the originals it
/// replaced) and the restored originals regain theirs after an Undo.
///
/// [scheduleScan] stands in for the quality scan in tests.
void refreshAfterCombine({
  required List<String> originalIds,
  required String mergedId,
  @visibleForTesting
  void Function(Iterable<String> diveIds) scheduleScan = scheduleQualityScan,
}) {
  final ids = [...originalIds, mergedId];
  scheduleScan(ids);
  scheduleSensorSummaryRefresh(ids, force: true);
  scheduleDerivedMetricsRefresh(ids, force: true);
}
