import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/health_export_runner.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_export_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';
import '../../fakes/fake_health_export_service.dart';

/// The Apple Health export providers (issue #2931): no Health off iOS, and a
/// runner that reads the dive from the database.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
  });

  tearDown(tearDownTestDatabase);

  Future<ProviderContainer> container({
    FakeHealthExportService? service,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        if (service != null)
          healthExportServiceProvider.overrideWithValue(service),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('offers no Apple Health off iOS', () async {
    final c = await container();

    expect(c.read(healthExportServiceProvider), isNull);
    expect(c.read(healthExportRunnerProvider), isNull);
  });

  test('saves a dive read from the database', () async {
    final service = FakeHealthExportService();
    final c = await container(service: service);
    final entry = DateTime.utc(2024, 6, 1, 14).millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'd1',
            diveDateTime: entry,
            entryTime: Value(entry),
            exitTime: Value(entry + const Duration(minutes: 40).inMilliseconds),
            bottomTime: const Value(2400),
            createdAt: 1,
            updatedAt: 4242,
          ),
        );

    final outcome = await c.read(healthExportRunnerProvider)!.exportDive('d1');

    expect(outcome, HealthExportOutcome.saved);
    expect(service.workouts['d1']?.syncVersion, 4242000000);
    expect(
      c.read(healthExportRecordStoreProvider).recordFor('d1')?.syncVersion,
      4242000000,
    );
  });

  test('fails a dive the database does not hold', () async {
    final c = await container(service: FakeHealthExportService());

    expect(
      await c.read(healthExportRunnerProvider)!.exportDive('missing'),
      HealthExportOutcome.failed,
    );
  });
}
