import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/database/open_check/open_check_store.dart';
import 'package:submersion/features/dive_energy/data/repositories/dive_energy_repository.dart';
import 'package:submersion/features/dive_import/data/services/apple_watch_computer.dart';
import 'package:submersion/features/dive_import/data/services/health_body_measurement_import_service.dart';
import 'package:submersion/features/dive_import/data/services/health_auto_import_service.dart';
import 'package:submersion/features/dive_import/domain/entities/imported_dive.dart';
import 'package:submersion/features/dive_import/domain/entities/health_body_measurement.dart';
import 'package:submersion/features/dive_import/domain/services/health_import_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/domain/services/profile_alignment.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/divers/data/repositories/diver_health_measurement_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

class _Health extends Fake implements HealthImportService {
  List<ImportedDive> workouts = [];
  List<HealthBodyMeasurement> bodyMeasurements = [];
  HealthPermissionStatus status = HealthPermissionStatus.granted;
  int fetches = 0;

  @override
  Future<HealthPermissionStatus> permissionStatus() async => status;

  @override
  Future<List<ImportedDive>> fetchDives({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    fetches++;
    // HealthKit reads by true instant and hands back wall-clock times.
    return [
      for (final w in workouts)
        if (!fromWallClockUtc(w.startTime).isBefore(startDate) &&
            !fromWallClockUtc(w.startTime).isAfter(endDate))
          w,
    ];
  }

  @override
  ImportSource get source => ImportSource.appleWatch;

  @override
  Future<List<HealthBodyMeasurement>> fetchBodyMeasurements({
    required DateTime start,
    required DateTime end,
  }) async => bodyMeasurements;
}

/// A merge that always fails, as a full disk or a broken row would.
class _FailingConsolidation extends DiveConsolidationService {
  _FailingConsolidation(super.dives);

  @override
  Future<DiveConsolidationOutcome> apply({
    required String targetDiveId,
    required List<String> secondaryDiveIds,
    ConsolidationAlignment? alignment,
    Map<String, int> placements = const {},
    Set<String>? leaveOutTankIds,
    bool? treatAsBackup,
  }) async => throw StateError('merge failed');
}

/// The automatic Apple Health import (issue #637): each new workout fills a
/// draft, joins a downloaded dive or imports as new; a plan's day or an
/// unclear match waits for the diver and is announced once.
void main() {
  late AppDatabase db;
  late DiveRepository dives;
  late SharedPreferences prefs;
  late _Health health;
  String? bound = 'a';
  // Wall clock flagged UTC, as dive times are.
  final ten = DateTime.utc(2026, 7, 17, 10);
  // A true instant, as the app's clock is: 13:00 on the device.
  final now = DateTime(2026, 7, 17, 13);
  final created = DateTime.utc(2026, 7, 1).millisecondsSinceEpoch;

  ImportedDive workout(String id, DateTime start, {double? calories}) =>
      ImportedDive(
        activeEnergyKcal: calories,
        sourceId: id,
        source: ImportSource.appleWatch,
        startTime: start,
        endTime: start.add(const Duration(minutes: 45)),
        maxDepth: 18,
        profile: const [],
      );

  HealthAutoImportService service({
    HealthBodyMeasurementImportService? bodyMeasurementImporter,
    String? Function()? bodyCompositionDiverId,
  }) => HealthAutoImportService(
    health: health,
    prefs: prefs,
    boundDiverId: () => bound,
    dives: dives,
    bodyMeasurementImporter: bodyMeasurementImporter,
    bodyCompositionDiverId: bodyCompositionDiverId,
  );

  setUp(() async {
    db = await setUpTestDatabase();
    dives = DiveRepository();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    health = _Health();
    bound = 'a';
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'a',
            name: 'a',
            createdAt: created,
            updatedAt: created,
          ),
        );
  });

  tearDown(() => tearDownTestDatabase());

  test('with the switch off nothing is read or written', () async {
    bound = null;
    health.workouts = [workout('w1', ten)];

    final result = await service().run(now: now);

    expect(health.fetches, 0);
    expect(result.newDiveIds, isEmpty);
  });

  test(
    'automatic import stores body measurements for the selected diver',
    () async {
      final measuredAt = DateTime.utc(2026, 7, 17, 12);
      health.bodyMeasurements = [
        HealthBodyMeasurement(
          id: 'bodyMass:sample-1',
          type: HealthBodyMeasurementType.bodyMass,
          value: 82,
          canonicalUnit: 'kg',
          sourceUnit: 'kg',
          measuredAt: measuredAt,
          endedAt: measuredAt,
          sourceId: 'scale-1',
          sourceName: 'Scale',
          sourceDeviceId: 'watch-1',
        ),
      ];
      final importer = HealthBodyMeasurementImportService(
        health: health,
        measurements: DiverHealthMeasurementRepository(db),
      );

      final result = await service(
        bodyMeasurementImporter: importer,
        bodyCompositionDiverId: () => 'a',
      ).run(now: now);

      expect(result.isEmpty, isTrue);
      final rows = await DiverHealthMeasurementRepository(db).getForDiver('a');
      expect(rows, hasLength(1));
      expect(rows.single.value, 82);
      expect(rows.single.sourceName, 'Scale');
    },
  );

  test(
    'a body-composition import failure does not block watch import',
    () async {
      health.workouts = [workout('w1', ten)];
      final importer = _FailingBodyMeasurementImportService(
        health,
        DiverHealthMeasurementRepository(db),
      );

      final result = await service(
        bodyMeasurementImporter: importer,
        bodyCompositionDiverId: () => 'a',
      ).run(now: now);

      expect(result.newDiveIds, [
        healthDiveId(diverId: 'a', workoutUuid: 'w1'),
      ]);
    },
  );

  test('a bound diver who was deleted gets nothing read or written', () async {
    bound = 'deleted-diver';
    health.workouts = [workout('w1', ten)];

    final result = await service().run(now: now);

    expect(health.fetches, 0);
    expect(result.isEmpty, isTrue);
  });

  test('a new workout imports as a numbered watch dive', () async {
    health.workouts = [workout('w1', ten)];

    final result = await service().run(now: now);

    final id = healthDiveId(diverId: 'a', workoutUuid: 'w1');
    expect(result.newDiveIds, [id]);
    final dive = (await dives.getDiveById(id))!;
    expect(dive.maxDepth, 18);
    expect(dive.diveNumber, 1);
    expect(await dives.getComputerIdForDive(id), isNotNull);
  });

  test('a new watch dive gets its data source in the same run', () async {
    health.workouts = [
      ImportedDive(
        sourceId: 'w1',
        source: ImportSource.appleWatch,
        startTime: ten,
        endTime: ten.add(const Duration(minutes: 45)),
        maxDepth: 18,
        profile: const [
          ImportedProfileSample(timeSeconds: 0, depth: 0),
          ImportedProfileSample(timeSeconds: 60, depth: 18),
        ],
      ),
    ];

    final result = await service().run(now: now);

    final sources = await db.select(db.diveDataSources).get();
    expect(sources.map((s) => s.diveId), result.newDiveIds);
    expect((await OpenCheckStore.read(db)).repairsOwed, isFalse);
  });

  test('a workout already imported is not imported again', () async {
    health.workouts = [workout('w1', ten)];

    await service().run(now: now);
    final again = await service().run(now: now.add(const Duration(hours: 1)));

    expect(again.newDiveIds, isEmpty);
    expect(await dives.getAllDives(diverId: 'a'), hasLength(1));
  });

  test('a workout fills the draft its taps cover', () async {
    final draft = await dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: ten,
        entryTime: ten,
        exitTime: ten.add(const Duration(minutes: 50)),
        notes: 'turtle at the wall',
        isDraft: true,
      ),
    );
    health.workouts = [workout('w1', ten.add(const Duration(minutes: 2)))];

    final result = await service().run(now: now);

    expect(result.filledDraftIds, hasLength(1));
    final filled = (await dives.getDiveById(result.filledDraftIds.single))!;
    expect(filled.isDraft, isFalse);
    expect(filled.notes, 'turtle at the wall');
    expect(filled.maxDepth, 18);
    expect(filled.diveNumber, isNotNull);
    final remaining = await dives.getAllDives(diverId: 'a');
    expect(remaining.where((d) => d.isDraft), isEmpty);
    expect(remaining, hasLength(1));
    expect(draft.id, isNotEmpty);
  });

  test(
    'a workout joins the downloaded dive it matches, which stays main',
    () async {
      final downloaded = await dives.createDive(
        Dive(
          id: '',
          diverId: 'a',
          dateTime: ten,
          entryTime: ten,
          exitTime: ten.add(const Duration(minutes: 45)),
          runtime: const Duration(minutes: 45),
          maxDepth: 18.2,
          diveNumber: 1,
        ),
      );
      final energy = DiveEnergyRepository(db);
      await energy.setManualOverride(
        diveId: downloaded.id,
        activeKilocalories: 400,
      );
      health.workouts = [workout('w1', ten, calories: 321)];

      final result = await service().run(now: now);

      expect(
        (await energy.resolvedForDive(downloaded.id))!.activeKilocalories,
        400,
      );
      await energy.clearManualOverride(downloaded.id);
      final imported = await energy.resolvedForDive(downloaded.id);
      expect(imported!.activeKilocalories, 321);
      expect(imported.sourceId, 'w1');
      expect(imported.provenance.name, 'imported');
      expect(result.consolidatedIds, [downloaded.id]);
      expect(result.newDiveIds, isEmpty);
      expect(await dives.getAllDives(diverId: 'a'), hasLength(1));
      expect((await dives.getDiveById(downloaded.id))!.maxDepth, 18.2);
    },
  );

  test('a dive downloaded two hours ago is found east of UTC too, with the '
      'app\'s own clock (run this file under TZ=Australia/Sydney)', () async {
    final start = asWallClockUtc(
      DateTime.now().subtract(const Duration(hours: 2)),
    );
    final downloaded = await dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: start,
        entryTime: start,
        exitTime: start.add(const Duration(minutes: 45)),
        runtime: const Duration(minutes: 45),
        maxDepth: 18.2,
        diveNumber: 1,
      ),
    );
    health.workouts = [workout('w1', start)];

    final result = await service().run();

    expect(result.consolidatedIds, [downloaded.id]);
    expect(result.newDiveIds, isEmpty);
  });

  test(
    'a workout merged into a dive on another device is not merged again',
    () async {
      final downloaded = await dives.createDive(
        Dive(
          id: '',
          diverId: 'a',
          dateTime: ten,
          entryTime: ten,
          exitTime: ten.add(const Duration(minutes: 45)),
          runtime: const Duration(minutes: 45),
          maxDepth: 18.2,
          diveNumber: 1,
        ),
      );
      // The other device's merge reached this one as the watch dive's
      // tombstone.
      await SyncRepository().logDeletion(
        entityType: 'dives',
        recordId: healthDiveId(diverId: 'a', workoutUuid: 'w1'),
      );
      health.workouts = [workout('w1', ten)];

      final result = await service().run(now: now);

      expect(result.consolidatedIds, isEmpty);
      expect(result.newDiveIds, isEmpty);
      expect(await dives.getAllDives(diverId: 'a'), [
        isA<Dive>().having((d) => d.id, 'id', downloaded.id),
      ]);
    },
  );

  test('a workout that fits two drafts is reported, not written', () async {
    for (final (entry, exit) in [
      (
        ten.subtract(const Duration(minutes: 20)),
        ten.add(const Duration(minutes: 5)),
      ),
      (
        ten.add(const Duration(minutes: 20)),
        ten.add(const Duration(minutes: 60)),
      ),
    ]) {
      await dives.createDive(
        Dive(
          id: '',
          diverId: 'a',
          dateTime: entry,
          entryTime: entry,
          exitTime: exit,
          isDraft: true,
        ),
      );
    }
    health.workouts = [workout('w1', ten)];

    final result = await service().run(now: now);

    expect(result.reviewWorkoutIds, ['w1']);
    expect(result.newDiveIds, isEmpty);
    expect(
      (await dives.getAllDives(diverId: 'a')).where((d) => d.isDraft),
      hasLength(2),
    );
  });

  test('a plan of the day is held for the diver, never filled here', () async {
    final plan = await dives.createPlannedDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: ten.subtract(const Duration(hours: 1)),
      ),
    );
    health.workouts = [workout('w1', ten)];

    final result = await service().run(now: now);

    expect(result.planReviewWorkoutIds, ['w1']);
    expect(result.newDiveIds, isEmpty);
    expect((await dives.getDiveById(plan.id))!.isPlanned, isTrue);
  });

  test('a held workout is announced once', () async {
    await dives.createPlannedDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: ten.subtract(const Duration(hours: 1)),
      ),
    );
    health.workouts = [workout('w1', ten)];

    await service().run(now: now);
    final again = await service().run(now: now.add(const Duration(hours: 1)));

    expect(again.planReviewWorkoutIds, isEmpty);
  });

  test('a merge that fails writes nothing, and a later run retries it, '
      'however long after', () async {
    // Three days back: older than the one-day overlap.
    final early = ten.subtract(const Duration(days: 3));
    final downloaded = await dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: early,
        entryTime: early,
        exitTime: early.add(const Duration(minutes: 45)),
        runtime: const Duration(minutes: 45),
        maxDepth: 18.2,
        diveNumber: 1,
      ),
    );
    health.workouts = [workout('w1', early)];

    final failed = await HealthAutoImportService(
      health: health,
      prefs: prefs,
      boundDiverId: () => bound,
      dives: dives,
      consolidation: _FailingConsolidation(dives),
    ).run(now: now);

    expect(failed.consolidatedIds, isEmpty);
    expect(await dives.getAllDives(diverId: 'a'), hasLength(1));
    // The next run reads from the failed workout's start, not this run's.
    expect(
      prefs.getInt(SettingsKeys.healthImportWatermark),
      fromWallClockUtc(
        early,
      ).add(HealthAutoImportService.overlap).millisecondsSinceEpoch,
    );

    final later = await service().run(now: now.add(const Duration(days: 1)));

    expect(later.consolidatedIds, [downloaded.id]);
    expect(await dives.getAllDives(diverId: 'a'), hasLength(1));
  });

  test('the next run starts from this one', () async {
    await service().run(now: now);

    expect(
      prefs.getInt(SettingsKeys.healthImportWatermark),
      now.millisecondsSinceEpoch,
    );
  });

  test('without read access nothing is fetched', () async {
    health.status = HealthPermissionStatus.denied;
    health.workouts = [workout('w1', ten)];

    final result = await service().run(now: now);

    expect(health.fetches, 0);
    expect(result.newDiveIds, isEmpty);
  });
}

class _FailingBodyMeasurementImportService
    extends HealthBodyMeasurementImportService {
  _FailingBodyMeasurementImportService(
    HealthImportService health,
    DiverHealthMeasurementRepository measurements,
  ) : super(health: health, measurements: measurements);

  @override
  Future<HealthBodyMeasurementImportResult> run({
    required String diverId,
    required DateTime start,
    required DateTime end,
  }) async => throw StateError('body measurement import failed');
}
