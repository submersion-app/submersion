import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_conditions_fetcher_provider.dart';
import 'package:submersion/features/import_wizard/domain/models/unified_import_result.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';

import '../../../../helpers/mock_providers.dart';

class _Conditions extends Fake implements BulkConditionsService {
  _Conditions({this.during});

  /// What happens while the run is going on.
  final void Function()? during;

  /// Whether the run still wanted the dive after [during].
  bool? wanted;
  final runs = <(Set<String>?, Duration?, String?)>[];

  @override
  Future<BulkConditionsResult> run({
    String? diverId,
    Set<String>? diveIds,
    void Function(BulkConditionsProgress)? onProgress,
    bool Function()? isCancelled,
    Duration? requestTimeout,
    String? operationId,
    Future<bool> Function(String diveId)? isWanted,
  }) async {
    runs.add((diveIds, requestTimeout, operationId));
    during?.call();
    wanted = await isWanted!(diveIds!.first);
    return const BulkConditionsResult(
      filled: 1,
      unavailable: 0,
      unchanged: 0,
      total: 1,
      cancelled: false,
    );
  }
}

/// Issue #6272: the fetch follows "Assign dive site automatically".
void main() {
  const result = UnifiedImportResult(
    importedCounts: {},
    consolidatedCount: 0,
    skippedCount: 0,
    importedDiveIds: ['d1'],
    fromDeviceDownload: true,
  );

  Future<_Conditions> fetchWith({required bool autoAssign}) async {
    final conditions = _Conditions();
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(
          (_) => MockSettingsNotifier(
            AppSettings(autoAssignSiteOnDownload: autoAssign),
          ),
        ),
        bulkConditionsServiceProvider.overrideWithValue(conditions),
      ],
    );
    addTearDown(container.dispose);
    await downloadConditionsFetcherFor(
      container.read,
    ).fetch(result, operationId: 'import');
    return conditions;
  }

  test('fetches for the new dives, with a limit on each request', () async {
    final conditions = await fetchWith(autoAssign: true);
    expect(conditions.runs.single.$1, {'d1'});
    expect(conditions.runs.single.$2, kDownloadConditionsTimeout);
    expect(conditions.runs.single.$3, 'import');
    expect(conditions.wanted, isTrue);
  });

  test('a run stops wanting dives once the switch is turned off', () async {
    final settings = MockSettingsNotifier(
      const AppSettings(autoAssignSiteOnDownload: true),
    );
    final conditions = _Conditions(
      during: () =>
          settings.state = const AppSettings(autoAssignSiteOnDownload: false),
    );
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((_) => settings),
        bulkConditionsServiceProvider.overrideWithValue(conditions),
      ],
    );
    addTearDown(container.dispose);

    await downloadConditionsFetcherFor(container.read).fetch(result);

    expect(conditions.runs, hasLength(1));
    expect(conditions.wanted, isFalse);
  });

  test('fetches nothing with the switch off', () async {
    final conditions = await fetchWith(autoAssign: false);
    expect(conditions.runs, isEmpty);
  });
}
