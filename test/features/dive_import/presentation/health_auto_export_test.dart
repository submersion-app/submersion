import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/domain/entities/health_export_record.dart';
import 'package:submersion/features/dive_import/presentation/health_auto_export.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_export_providers.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_export_scheduler_provider.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/test_database.dart';
import '../fakes/fake_health_export_service.dart';

/// The automatic Apple Health sweep (issue #2931), against the log in the
/// database: it saves the bound diver's dives and removes deleted ones.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'a',
            name: 'a',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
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
        healthExportServiceProvider.overrideWithValue(service),
        healthSettingsProvider.overrideWith(
          (ref) =>
              HealthSettingsNotifier(prefs, diverExists: (_) async => true),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<void> addDive(String id, DateTime at) {
    final entry = at.millisecondsSinceEpoch;
    return db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: id,
            diverId: const Value('a'),
            diveDateTime: entry,
            entryTime: Value(entry),
            exitTime: Value(entry + const Duration(minutes: 40).inMilliseconds),
            bottomTime: const Value(2400),
            createdAt: 1,
            updatedAt: 7,
          ),
        );
  }

  test(
    'backfill replaces one workout when historical weight changes',
    () async {
      final service = FakeHealthExportService();
      final c = await container(service: service);
      final at = DateTime.utc(2024, 6, 2);
      await addDive('d', at);
      await c
          .read(healthSettingsProvider.notifier)
          .enableExport('a', since: DateTime.utc(2024, 6));
      Future<void> weight(double kg, int version) async {
        await db
            .into(db.diverWeightEntries)
            .insertOnConflictUpdate(
              DiverWeightEntriesCompanion.insert(
                id: 'w',
                diverId: 'a',
                measuredAt: at.millisecondsSinceEpoch - 1,
                weightKg: kg,
                createdAt: 1,
                updatedAt: version,
              ),
            );
      }

      await weight(70, 1);
      expect((await runHealthAutoExport(c))?.saved, 1);
      final first = service.workouts.values.single;
      expect(first.activeKilocalories, closeTo(220.5, 0.001));
      expect((await runHealthAutoExport(c))?.saved, 0);
      await weight(80, 2);
      expect((await runHealthAutoExport(c))?.saved, 1);
      expect(
        service.workouts.values.single.activeKilocalories,
        closeTo(252, 0.001),
      );
      expect(
        service.workouts.values.single.syncVersion,
        greaterThan(first.syncVersion),
      );
      expect((await runHealthAutoExport(c))?.saved, 0);
      expect(service.saveCalls, ['d', 'd']);
      await db.delete(db.diverWeightEntries).go();
      expect((await runHealthAutoExport(c))?.saved, 1);
      expect(service.workouts.values.single.activeKilocalories, isNull);
      expect((await runHealthAutoExport(c))?.saved, 0);
    },
  );

  test('does nothing off iOS', () async {
    final c = await container();

    expect(c.read(healthExportSweepProvider), isNull);
    expect(await runHealthAutoExport(c), isNull);
  });

  test("saves the bound diver's dives from the start date", () async {
    final service = FakeHealthExportService();
    final c = await container(service: service);
    await addDive('before', DateTime.utc(2024, 5, 31));
    await addDive('after', DateTime.utc(2024, 6, 2));
    await c
        .read(healthSettingsProvider.notifier)
        .enableExport('a', since: DateTime.utc(2024, 6));
    final progress = <(int, int)>[];

    final result = await runHealthAutoExport(
      c,
      onProgress: (done, total) => progress.add((done, total)),
    );

    expect(result?.saved, 1);
    expect(service.saveCalls, ['after']);
    expect(progress, [(0, 1), (1, 1)]);
  });

  test('removes the workout of a dive no longer in the log', () async {
    final service = FakeHealthExportService();
    final c = await container(service: service);
    await addDive('kept', DateTime.utc(2024, 6, 2));
    final records = c.read(healthExportRecordStoreProvider);
    for (final id in ['kept', 'gone']) {
      await records.save(
        HealthExportRecord(
          diveId: id,
          workoutUuid: 'w-$id',
          syncVersion: 7,
          exportedAt: DateTime.utc(2024),
        ),
      );
    }

    final result = await runHealthAutoExport(c);

    expect(result?.removed, 1);
    expect(service.deleteCalls, ['gone']);
    expect(records.recordFor('kept'), isNotNull);
  });
  test('the shared scheduler sweeps the bound diver', () async {
    final service = FakeHealthExportService();
    final c = await container(service: service);
    await addDive('after', DateTime.utc(2024, 6, 2));
    await c
        .read(healthSettingsProvider.notifier)
        .enableExport('a', since: DateTime.utc(2024, 6));

    await c.read(healthExportSchedulerProvider).poke();

    expect(service.saveCalls, ['after']);
  });

  test('a run now answers with its result and progress', () async {
    final service = FakeHealthExportService();
    final c = await container(service: service);
    await addDive('after', DateTime.utc(2024, 6, 2));
    await c
        .read(healthSettingsProvider.notifier)
        .enableExport('a', since: DateTime.utc(2024, 6));
    final progress = <(int, int)>[];

    final result = await runHealthExportNow(
      c,
      onProgress: (done, total) => progress.add((done, total)),
    );

    expect(result?.saved, 1);
    expect(progress, [(0, 1), (1, 1)]);
  });
}
