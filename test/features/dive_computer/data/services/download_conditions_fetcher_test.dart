import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_computer/data/services/download_conditions_fetcher.dart';
import 'package:submersion/features/import_wizard/domain/models/diver_import_outcome.dart';
import 'package:submersion/features/import_wizard/domain/models/unified_import_result.dart';

UnifiedImportResult _result({
  List<String> imported = const [],
  List<DiverImportOutcome> outcomes = const [],
  List<String> merged = const [],
}) => UnifiedImportResult(
  importedCounts: const {},
  consolidatedCount: 0,
  skippedCount: 0,
  importedDiveIds: imported,
  diverOutcomes: outcomes,
  mergedOrReplacedDiveIds: merged,
  fromDeviceDownload: true,
);

/// Issue #6272: the weather of a download's new dives.
void main() {
  late List<Set<String>> filled;
  late List<String?> operations;
  setUp(() {
    filled = [];
    operations = [];
  });

  DownloadConditionsFetcher fetcher({
    Future<bool> Function(String? diverId)? enabled,
    Object? failure,
  }) => DownloadConditionsFetcher(
    isEnabledFor: enabled ?? (_) async => true,
    fill: (ids, operationId) async {
      if (failure != null) throw failure;
      filled.add(ids);
      operations.add(operationId);
    },
  );

  test('fills the new dives in one run, not the merged ones', () async {
    await fetcher().fetch(
      _result(imported: ['a', 'b'], merged: ['old']),
      operationId: 'import',
    );
    expect(filled, [
      {'a', 'b'},
    ]);
    expect(operations, ['import']);
  });

  test('asks nothing when the switch is off', () async {
    await fetcher(enabled: (_) async => false).fetch(_result(imported: ['a']));
    expect(filled, isEmpty);
  });

  test('asks nothing for a download without new dives', () async {
    await fetcher().fetch(_result(merged: ['old']));
    expect(filled, isEmpty);
  });

  test('follows the switch of each profile the dives went to', () async {
    await fetcher(enabled: (id) async => id == 'other').fetch(
      _result(
        imported: ['a'],
        outcomes: const [
          DiverImportOutcome(
            diverId: 'other',
            name: 'Diver B',
            isNew: false,
            isActive: false,
            diveIds: ['b'],
          ),
        ],
      ),
      activeDiverId: 'me',
    );
    expect(filled, [
      {'b'},
    ]);
  });

  test('a failure never reaches the import', () async {
    await fetcher(
      failure: StateError('locked'),
    ).fetch(_result(imported: ['a']));
    await fetcher(
      enabled: (_) async => throw StateError('no settings'),
    ).fetch(_result(imported: ['a']));
    expect(filled, isEmpty);
  });
}
