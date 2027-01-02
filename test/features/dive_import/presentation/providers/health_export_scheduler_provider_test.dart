import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_energy/data/repositories/dive_energy_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_import/data/services/health_export_scheduler.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_export_providers.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_export_scheduler_provider.dart';

import '../../../../helpers/test_database.dart';

/// The one gate for sweeps to Apple Health (issue #2931) and the database
/// changes that start one.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
  });

  tearDown(tearDownTestDatabase);

  Future<void> addSite(AppDatabase db, String id) => db
      .into(db.diveSites)
      .insert(
        DiveSitesCompanion.insert(
          id: id,
          name: 'Salt Pier',
          createdAt: 1,
          updatedAt: 1,
        ),
      );

  Future<void> addDive(AppDatabase db, String id) => db
      .into(db.dives)
      .insert(
        DivesCompanion.insert(
          id: id,
          diveDateTime: 1,
          entryTime: const Value(1),
          createdAt: 1,
          updatedAt: 1,
        ),
      );

  /// A scheduler that runs as soon as a change arrives, counting its runs.
  (HealthExportScheduler, List<int>) counting() {
    final runs = <int>[];
    final scheduler = HealthExportScheduler(
      run: () async => runs.add(runs.length + 1),
      quietPeriod: Duration.zero,
    );
    addTearDown(scheduler.dispose);
    return (scheduler, runs);
  }

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 50));

  test(
    'independent changes to calories and body weight both schedule an export',
    () async {
      await addDive(db, 'd');
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: 'owner',
              name: 'Ana',
              createdAt: 1,
              updatedAt: 1,
            ),
          );
      final (scheduler, runs) = counting();
      final follow = followHealthExportChanges(
        scheduler,
        DatabaseService.instance,
      );
      addTearDown(follow.cancel);
      await DiveEnergyRepository(
        db,
      ).setManualOverride(diveId: 'd', activeKilocalories: 240);
      await settle();
      expect(runs, hasLength(1));
      await db
          .into(db.diverWeightEntries)
          .insert(
            DiverWeightEntriesCompanion.insert(
              id: 'w',
              diverId: 'owner',
              measuredAt: 1,
              weightKg: 70,
              createdAt: 1,
              updatedAt: 1,
            ),
          );
      await settle();
      expect(runs, hasLength(2));
    },
  );

  test('a dive or a dive site write starts a run', () async {
    final (scheduler, runs) = counting();
    final follow = followHealthExportChanges(
      scheduler,
      DatabaseService.instance,
    );
    addTearDown(follow.cancel);

    await addSite(db, 's1');
    await settle();
    expect(runs, hasLength(1));

    await addDive(db, 'd1');
    await settle();
    expect(runs, hasLength(2));
  });

  test('a dive computer or a dive source write starts a run, since either '
      'can show an Apple Watch recorded the dive', () async {
    final (scheduler, runs) = counting();
    final follow = followHealthExportChanges(
      scheduler,
      DatabaseService.instance,
    );
    addTearDown(follow.cancel);
    await addDive(db, 'd1');
    await settle();
    final before = runs.length;

    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion.insert(
            id: 'watch',
            name: 'Apple Watch',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await settle();
    expect(runs, hasLength(before + 1));

    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'src',
            diveId: 'd1',
            computerId: const Value('watch'),
            importedAt: DateTime.utc(2024),
            createdAt: DateTime.utc(2024),
          ),
        );
    await settle();
    expect(runs, hasLength(before + 2));
  });

  test('follows the database installed after a storage move', () async {
    final (scheduler, runs) = counting();
    final follow = followHealthExportChanges(
      scheduler,
      DatabaseService.instance,
    );
    addTearDown(follow.cancel);
    final moved = createTestDatabase();
    addTearDown(moved.close);

    DatabaseService.instance.setTestDatabase(moved);
    await addSite(db, 'old');
    await settle();
    expect(runs, isEmpty);

    await addSite(moved, 'new');
    await settle();
    expect(runs, hasLength(1));
    // tearDownTestDatabase closes the installed database: hand back [db].
    DatabaseService.instance.setTestDatabase(db);
  });

  test('a run now waits for the scheduled run in flight', () async {
    final gate = Completer<void>();
    final scheduler = HealthExportScheduler(run: () => gate.future);
    final c = ProviderContainer(
      overrides: [
        healthExportServiceProvider.overrideWithValue(null),
        healthExportSchedulerProvider.overrideWithValue(scheduler),
      ],
    );
    addTearDown(c.dispose);
    addTearDown(scheduler.dispose);

    unawaited(scheduler.poke());
    var answered = false;
    final now = runHealthExportNow(c).then((_) => answered = true);
    await settle();
    expect(answered, isFalse);

    gate.complete();
    await now;
    expect(answered, isTrue);
  });
}
