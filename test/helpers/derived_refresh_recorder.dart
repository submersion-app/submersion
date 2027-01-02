import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';

/// The dives whose sensor summaries and derived metrics are asked for again
/// until the running test ends, one entry per request. Recorded also while
/// the schedulers are off, as they are in tests.
({List<Set<String>> summaries, List<Set<String>> metrics})
recordDerivedRefreshes() {
  final summaries = <Set<String>>[];
  final metrics = <Set<String>>[];
  final sensorScheduler = SensorSummaryScheduler.instance;
  final metricsScheduler = DerivedMetricsScheduler.instance;
  final previousSummary = sensorScheduler.summaryRequestListener;
  final previousMetrics = metricsScheduler.requestListener;
  sensorScheduler.summaryRequestListener = (ids, _) => summaries.add({...ids});
  metricsScheduler.requestListener = (ids, _) => metrics.add({...ids});
  addTearDown(() {
    sensorScheduler.summaryRequestListener = previousSummary;
    metricsScheduler.requestListener = previousMetrics;
  });
  return (summaries: summaries, metrics: metrics);
}
