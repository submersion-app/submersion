import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';

/// Has the sensor summaries and derived metrics of [diveIds] built again once
/// their weather was written. The write re-stamps the dive, and a stored
/// result with another stamp is not read, although weather has no part in it.
///
/// Call it once per run, not per dive: each batch of summaries ends with a
/// pass over the findings of all gear.
void refreshAfterWeatherWrite(Set<String> diveIds) {
  if (diveIds.isEmpty) return;
  scheduleSensorSummaryRefresh(diveIds);
  scheduleDerivedMetricsRefresh(diveIds);
}
