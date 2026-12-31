import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';
import 'package:submersion/features/import_wizard/data/adapters/import_refresh.dart';

/// What an import queues for the dives it wrote: each new dive and each
/// existing dive it consolidated into, replaced a source of or corrected.
void main() {
  final derivedRequests = <(Set<String>, bool)>[];
  final summaryRequests = <(Set<String>, bool)>[];
  final scanned = <String>[];
  // Process-wide hooks: put back whatever was installed before, not null.
  void Function(Set<String>, bool)? previousDerivedListener;
  void Function(Set<String>, bool)? previousSummaryListener;

  setUp(() {
    derivedRequests.clear();
    summaryRequests.clear();
    scanned.clear();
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

  /// Each request as "ids plain|forced", since a record holding a set does
  /// not compare by content.
  List<String> described(List<(Set<String>, bool)> requests) => [
    for (final (ids, force) in requests)
      '${(ids.toList()..sort()).join(',')} ${force ? 'forced' : 'plain'}',
  ];

  test('an existing dive the import changed is scanned and its summary and '
      'metrics forced, beside the new dives', () {
    scheduleImportRefresh(
      importedIds: const ['new-1'],
      updatedExistingIds: const ['old-1'],
      scheduleScan: scanned.addAll,
    );

    expect(scanned, unorderedEquals(['new-1', 'old-1']));
    for (final requests in [derivedRequests, summaryRequests]) {
      expect(described(requests), ['new-1 plain', 'old-1 forced']);
    }
  });

  test('an import that changed no existing dive forces nothing', () {
    scheduleImportRefresh(
      importedIds: const ['new-1'],
      scheduleScan: scanned.addAll,
    );

    expect(scanned, ['new-1']);
    for (final requests in [derivedRequests, summaryRequests]) {
      expect(described(requests), ['new-1 plain']);
    }
  });

  test('a dive both created and updated is refreshed once, as new', () {
    scheduleImportRefresh(
      importedIds: const ['d1'],
      updatedExistingIds: const ['d1'],
      scheduleScan: scanned.addAll,
    );

    expect(scanned, ['d1']);
    expect(described(derivedRequests), ['d1 plain']);
  });
}
