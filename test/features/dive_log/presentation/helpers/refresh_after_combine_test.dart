import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/dive_log/presentation/helpers/refresh_after_combine.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';

/// The refresh a combine and its Undo run: the merged dive and the
/// originals each get their findings, sensor summary and derived metrics
/// again.
void main() {
  final derivedRequests = <(Set<String>, bool)>[];
  final summaryRequests = <(Set<String>, bool)>[];
  // Process-wide hooks: put back whatever was installed before, not null.
  void Function(Set<String>, bool)? previousDerivedListener;
  void Function(Set<String>, bool)? previousSummaryListener;

  setUp(() {
    derivedRequests.clear();
    summaryRequests.clear();
    previousDerivedListener = DerivedMetricsScheduler.instance.requestListener;
    previousSummaryListener =
        SensorSummaryScheduler.instance.summaryRequestListener;
    DerivedMetricsScheduler.instance.requestListener = (ids, force) =>
        derivedRequests.add((ids, force));
    SensorSummaryScheduler.instance.summaryRequestListener = (ids, force) =>
        summaryRequests.add((ids, force));
  });

  tearDown(() {
    DerivedMetricsScheduler.instance.requestListener = previousDerivedListener;
    SensorSummaryScheduler.instance.summaryRequestListener =
        previousSummaryListener;
  });

  test('scans the merged dive and the originals, and forces their summaries '
      'and metrics', () {
    final scanned = <String>[];

    refreshAfterCombine(
      originalIds: const ['a', 'b'],
      mergedId: 'm',
      scheduleScan: scanned.addAll,
    );

    expect(scanned, unorderedEquals(['a', 'b', 'm']));
    for (final requests in [derivedRequests, summaryRequests]) {
      expect(requests.single.$1, {'a', 'b', 'm'});
      expect(requests.single.$2, isTrue, reason: 'a forced refresh');
    }
  });
}
