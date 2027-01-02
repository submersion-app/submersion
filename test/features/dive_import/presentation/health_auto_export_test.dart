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
      // A dive without coordinates is a wall clock in the device zone.
      // Weights are absolute instants, including at the one-ms boundary.
      final at = DateTime.utc(2024, 6, 2);
      final entryInstant = DateTime(2024, 6, 2);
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
                measuredAt: entryInstant.millisecondsSinceEpoch - 1,
                weightKg: kg,
                createdAt: 1,
                updatedAt: version,
              ),
            );
      }

      await weight(70, 1);
      expect((await runHealthAutoExport(c))?.saved, 1);
      final first = service.workouts.values.single;
      expect(first.start.isAtSameMomentAs(entryInstant), isTrue);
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

  group('calories', () {
    late FakeHealthExportService service;
    late ProviderContainer c;
    final at = DateTime.utc(2024, 6, 2);

    setUp(() async {
      service = FakeHealthExportService();
      c = await container(service: service);
      await addDive('d', at);
      await c
          .read(healthSettingsProvider.notifier)
          .enableExport('a', since: DateTime.utc(2024, 6));
    });

    Future<void> weigh(double kg, int version, {double? bodyFat}) => db
        .into(db.diverWeightEntries)
        .insertOnConflictUpdate(
          DiverWeightEntriesCompanion.insert(
            id: 'w',
            diverId: 'a',
            // Two days before, so no device zone puts it after the dive.
            measuredAt: at
                .subtract(const Duration(days: 2))
                .millisecondsSinceEpoch,
            weightKg: kg,
            bodyFatPercent: Value(bodyFat),
            createdAt: 1,
            updatedAt: version,
          ),
        );

    HealthExportRecord record() =>
        c.read(healthExportRecordStoreProvider).recordFor('d')!;

    test(
      'a workout edit after revocation retains the energy cleanup obligation',
      () async {
        await weigh(70, 1);
        expect((await runHealthAutoExport(c))?.saved, 1);
        expect(record().mayHoldEnergy, isTrue);
        service.energyAuthorized = false;
        await db
            .update(db.dives)
            .write(const DivesCompanion(updatedAt: Value(1798690377347)));
        expect((await runHealthAutoExport(c))?.saved, 1);
        expect(record().energyOmitted, isTrue);
        expect(record().mayHoldEnergy, isTrue);
      },
    );

    test('are left out without permission, and added once allowed', () async {
      await weigh(70, 1);
      service.energyAuthorized = false;

      expect((await runHealthAutoExport(c))?.saved, 1);
      expect(service.workouts['d']!.activeKilocalories, isNull);
      expect(service.workouts['d']!.energyOmitted, isTrue);
      expect(record().energyOmitted, isTrue);
      expect(record().mayHoldEnergy, isFalse);
      expect((await runHealthAutoExport(c))?.saved, 0);
      expect(service.saveCalls, ['d']);

      service.energyAuthorized = true;
      expect((await runHealthAutoExport(c))?.saved, 1);
      expect(service.workouts['d']!.activeKilocalories, closeTo(220.5, 0.001));
      expect(record().energyOmitted, isFalse);
      expect(record().mayHoldEnergy, isTrue);
    });

    test('do not save again a dive exported before they existed, until '
        'they are allowed', () async {
      service.energyAuthorized = false;
      await runHealthAutoExport(c);
      await weigh(70, 1);

      final result = await runHealthAutoExport(c);
      expect(result?.saved, 0);
      expect(result?.failed, 0);
      expect(service.saveCalls, ['d']);
      expect(record().energyOmitted, isTrue);

      service.energyAuthorized = true;
      expect((await runHealthAutoExport(c))?.saved, 1);
    });

    test('that did not change leave the workout alone', () async {
      await weigh(70, 1);
      await runHealthAutoExport(c);

      await weigh(70, 2, bodyFat: 18);
      expect((await runHealthAutoExport(c))?.saved, 0);
      expect(service.saveCalls, ['d']);
      expect(record().energyRevision, 'weight:w:2');

      await weigh(80, 3);
      expect((await runHealthAutoExport(c))?.saved, 1);
    });

    test('are saved again when the receipt is not of this workout', () async {
      await weigh(70, 1);
      await runHealthAutoExport(c);
      await db.delete(db.diveEnergyExports).go();

      await weigh(70, 2);
      expect((await runHealthAutoExport(c))?.saved, 1);
    });

    test('are corrected on a dive before a later start date', () async {
      await weigh(70, 1);
      await runHealthAutoExport(c);
      await c
          .read(healthSettingsProvider.notifier)
          .enableExport('a', since: DateTime.utc(2024, 7));

      expect((await runHealthAutoExport(c))?.saved, 0);
      await db.delete(db.diverWeightEntries).go();
      expect((await runHealthAutoExport(c))?.saved, 1);
      expect(service.workouts['d']!.activeKilocalories, isNull);
    });

    test('are left as they are while saving is off', () async {
      await weigh(70, 1);
      await runHealthAutoExport(c);
      await c.read(healthSettingsProvider.notifier).disableExport();

      await weigh(80, 2);
      await runHealthAutoExport(c);
      expect(service.saveCalls, ['d']);
    });

    test('reach Health at the size of a real version', () async {
      // Health holds a version as a double: at this size, the next few
      // hundred whole numbers are all the same one.
      await db
          .update(db.dives)
          .write(const DivesCompanion(updatedAt: Value(1798690377347)));
      await weigh(70, 1);
      await runHealthAutoExport(c);

      for (final (kg, kcal) in [(80.0, 252.0), (90.0, 283.5)]) {
        await weigh(kg, kg.toInt());
        final result = await runHealthAutoExport(c);
        expect((result?.saved, result?.failed), (1, 0));
        expect(service.workouts['d']!.activeKilocalories, closeTo(kcal, 0.001));
      }
    });

    test('go above the version Health holds with others', () async {
      await weigh(70, 1);
      const version = 7 * 1000000;
      service.conflicts['d'] = version + 5;

      expect((await runHealthAutoExport(c))?.saved, 1);
      expect(service.workouts['d']!.syncVersion, version + 5 + 1024);
      expect(service.workouts['d']!.diveVersion, version);
      expect(record().workoutVersion, version + 5 + 1024);
    });

    test('do not cost the record of the workout when their receipt cannot be '
        'written', () async {
      await weigh(70, 1);
      await db.customStatement('DROP TABLE dive_energy_exports');

      expect((await runHealthAutoExport(c))?.saved, 1);
      expect(record().mayHoldEnergy, isTrue);
    });

    test('say whether a deleted dive may have left energy behind', () async {
      await runHealthAutoExport(c);
      await addDive('e', at);
      await weigh(70, 1);
      service.energyAuthorized = false;
      await runHealthAutoExport(c);
      service.energyAuthorized = true;
      await db
          .delete(db.dives)
          .delete(
            (await (db.select(
              db.dives,
            )..where((t) => t.id.equals('e'))).getSingle()),
          );
      await runHealthAutoExport(c);
      await db.delete(db.dives).go();
      await runHealthAutoExport(c);

      expect(service.deletedEnergy, {'e': false, 'd': true});
    });
  });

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
