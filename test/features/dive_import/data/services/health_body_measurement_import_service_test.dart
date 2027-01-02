import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/body_composition.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/health_body_measurement_import_service.dart';
import 'package:submersion/features/dive_import/data/services/healthkit_service.dart';
import 'package:submersion/features/dive_import/domain/entities/health_body_measurement.dart';
import 'package:submersion/features/dive_import/domain/services/health_import_service.dart';
import 'package:submersion/features/divers/data/repositories/diver_health_measurement_repository.dart';

import '../../../../helpers/test_database.dart';

class _Health extends Fake implements HealthImportService {
  HealthPermissionStatus status = HealthPermissionStatus.granted;
  List<HealthBodyMeasurement> measurements = [];
  Completer<void>? fetchStarted;
  Completer<void>? fetchRelease;
  int fetchCalls = 0;

  @override
  Future<HealthPermissionStatus> permissionStatus() async => status;

  @override
  Future<List<HealthBodyMeasurement>> fetchBodyMeasurements({
    required DateTime start,
    required DateTime end,
  }) async {
    fetchCalls++;
    final started = fetchStarted;
    if (started != null && !started.isCompleted) started.complete();
    final release = fetchRelease;
    if (release != null) await release.future;
    return measurements;
  }
}

void main() {
  late AppDatabase db;
  late DiverHealthMeasurementRepository repository;
  late _Health health;
  late HealthBodyMeasurementImportService importer;

  const diverId = 'diver-1';
  final measuredAt = DateTime.utc(2026, 12, 20, 8);

  HealthBodyMeasurement measurement(
    String id, {
    double value = 82,
    String sourceName = 'Example Scale',
  }) => HealthBodyMeasurement(
    id: id,
    type: HealthBodyMeasurementType.bodyMass,
    value: value,
    canonicalUnit: 'kg',
    sourceUnit: 'kg',
    measuredAt: measuredAt,
    endedAt: measuredAt,
    sourceId: 'scale-source',
    sourceName: sourceName,
    sourceDeviceId: 'watch-device',
    deviceModel: 'Watch',
  );

  setUp(() async {
    db = await setUpTestDatabase();
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: diverId,
            name: 'Eric',
            createdAt: measuredAt.millisecondsSinceEpoch,
            updatedAt: measuredAt.millisecondsSinceEpoch,
          ),
        );
    repository = DiverHealthMeasurementRepository(db);
    health = _Health();
    importer = HealthBodyMeasurementImportService(
      health: health,
      measurements: repository,
    );
  });

  tearDown(tearDownTestDatabase);

  test('denied permission skips the Health read and reconciliation', () async {
    health.status = HealthPermissionStatus.denied;

    final result = await importer.run(
      diverId: diverId,
      start: measuredAt.subtract(const Duration(days: 1)),
      end: measuredAt.add(const Duration(days: 1)),
    );

    expect(result.measurementCount, 0);
    expect(result.authoritative, isFalse);
    expect(result.permissionAmbiguous, isFalse);
    expect(await repository.getForDiver(diverId), isEmpty);
  });

  test('an empty repository upsert is a no-op', () async {
    await repository.upsertFromHealth(diverId: diverId, measurements: const []);

    expect(await repository.getForDiver(diverId), isEmpty);
  });

  test('upserts stable source ids without duplicating a retry', () async {
    health.measurements = [measurement('bodyMass:sample-1')];

    await importer.run(
      diverId: diverId,
      start: measuredAt.subtract(const Duration(days: 1)),
      end: measuredAt.add(const Duration(days: 1)),
    );
    await importer.run(
      diverId: diverId,
      start: measuredAt.subtract(const Duration(days: 1)),
      end: measuredAt.add(const Duration(days: 1)),
    );

    final rows = await repository.getForDiver(diverId);
    expect(rows, hasLength(1));
    expect(rows.single.id, '$diverId:bodyMass:sample-1');
    expect(rows.single.sourceName, 'Example Scale');

    final before = await (db.select(
      db.diverHealthMeasurements,
    )..where((t) => t.id.equals('$diverId:bodyMass:sample-1'))).getSingle();
    await importer.run(
      diverId: diverId,
      start: measuredAt.subtract(const Duration(days: 1)),
      end: measuredAt.add(const Duration(days: 1)),
    );
    final after = await (db.select(
      db.diverHealthMeasurements,
    )..where((t) => t.id.equals('$diverId:bodyMass:sample-1'))).getSingle();
    expect(after.createdAt, before.createdAt);
    expect(after.updatedAt, before.updatedAt);
    expect(after.hlc, before.hlc);

    await importer.run(
      diverId: diverId,
      start: measuredAt.subtract(const Duration(days: 1)),
      end: measuredAt.add(const Duration(days: 1)),
    );
    health.measurements = [
      measurement('bodyMass:sample-1', sourceName: 'Updated Scale'),
    ];
    await importer.run(
      diverId: diverId,
      start: measuredAt.subtract(const Duration(days: 1)),
      end: measuredAt.add(const Duration(days: 1)),
    );
    final changed = await (db.select(
      db.diverHealthMeasurements,
    )..where((t) => t.id.equals('$diverId:bodyMass:sample-1'))).getSingle();
    expect(changed.createdAt, before.createdAt);
    expect(changed.sourceName, 'Updated Scale');
  });

  test(
    'an empty read preserves history without a positive source identity',
    () async {
      health.measurements = [measurement('bodyMass:sample-1')];
      final start = measuredAt.subtract(const Duration(days: 1));
      final end = measuredAt.add(const Duration(days: 1));
      await importer.run(diverId: diverId, start: start, end: end);

      health.measurements = [];
      final result = await importer.run(
        diverId: diverId,
        start: start,
        end: end,
      );

      expect(result.authoritative, isTrue);
      expect(result.permissionAmbiguous, isFalse);
      expect(await repository.getForDiver(diverId), hasLength(1));
    },
  );

  test('serializes body reads across separate importer instances', () async {
    final firstFetch = Completer<void>();
    final releaseFirst = Completer<void>();
    final gatedHealth = _Health()
      ..fetchStarted = firstFetch
      ..fetchRelease = releaseFirst;
    final first = HealthBodyMeasurementImportService(
      health: gatedHealth,
      measurements: repository,
    );
    final second = HealthBodyMeasurementImportService(
      health: gatedHealth,
      measurements: repository,
    );
    final rangeStart = measuredAt.subtract(const Duration(days: 1));
    final rangeEnd = measuredAt.add(const Duration(days: 1));

    final firstRun = first.run(
      diverId: diverId,
      start: rangeStart,
      end: rangeEnd,
    );
    await firstFetch.future;
    final secondRun = second.run(
      diverId: diverId,
      start: rangeStart,
      end: rangeEnd,
    );
    await Future<void>.delayed(Duration.zero);
    expect(gatedHealth.fetchCalls, 1);

    releaseFirst.complete();
    await Future.wait([firstRun, secondRun]);
    expect(gatedHealth.fetchCalls, 2);
  });

  test('latest returns the newest plausible sample', () async {
    final older = measuredAt;
    final newer = measuredAt.add(const Duration(days: 1));
    await db.batch((batch) {
      batch.insertAll(db.diverHealthMeasurements, [
        DiverHealthMeasurementsCompanion.insert(
          id: '$diverId:height:older',
          diverId: diverId,
          measurementType: HealthBodyMeasurementType.height.name,
          value: 180,
          canonicalUnit: 'cm',
          sourceUnit: 'cm',
          measuredAt: older.millisecondsSinceEpoch,
          endedAt: older.millisecondsSinceEpoch,
          sourceId: 'scale-source',
          sourceName: 'Scale',
          sourceDeviceId: 'watch-device',
          createdAt: older.millisecondsSinceEpoch,
          updatedAt: older.millisecondsSinceEpoch,
        ),
        DiverHealthMeasurementsCompanion.insert(
          id: '$diverId:height:newer',
          diverId: diverId,
          measurementType: HealthBodyMeasurementType.height.name,
          value: 1810,
          canonicalUnit: 'cm',
          sourceUnit: 'cm',
          measuredAt: newer.millisecondsSinceEpoch,
          endedAt: newer.millisecondsSinceEpoch,
          sourceId: 'scale-source',
          sourceName: 'Scale',
          sourceDeviceId: 'watch-device',
          createdAt: newer.millisecondsSinceEpoch,
          updatedAt: newer.millisecondsSinceEpoch,
        ),
      ]);
    });

    final result = await repository.latest(
      diverId,
      HealthBodyMeasurementType.height,
      isPlausible: BodyComposition.isPlausibleHeight,
    );
    expect(result?.value, 180);
    expect(
      result?.measuredAt.millisecondsSinceEpoch,
      older.millisecondsSinceEpoch,
    );
  });

  test('an undetermined empty read preserves existing history', () async {
    health.measurements = [measurement('bodyMass:sample-1')];
    final start = measuredAt.subtract(const Duration(days: 1));
    final end = measuredAt.add(const Duration(days: 1));
    await importer.run(diverId: diverId, start: start, end: end);

    health.status = HealthPermissionStatus.undetermined;
    health.measurements = [];
    final result = await importer.run(diverId: diverId, start: start, end: end);

    expect(result.authoritative, isFalse);
    expect(result.permissionAmbiguous, isTrue);
    expect(await repository.getForDiver(diverId), hasLength(1));
  });

  test(
    'factory builds an importer and repository queries retain matching rows',
    () async {
      final factoryImporter = healthBodyMeasurementImporter(
        HealthKitService(isPlatformSupported: false),
        repository,
      );
      expect(factoryImporter, isA<HealthBodyMeasurementImportService>());

      health.measurements = [measurement('bodyMass:sample-1')];
      final start = measuredAt.subtract(const Duration(days: 1));
      final end = measuredAt.add(const Duration(days: 1));
      await importer.run(diverId: diverId, start: start, end: end);

      expect(
        (await repository.latest(
          diverId,
          HealthBodyMeasurementType.bodyMass,
        ))?.id,
        '$diverId:bodyMass:sample-1',
      );
      expect(
        await repository.latest(diverId, HealthBodyMeasurementType.height),
        isNull,
      );

      expect(await repository.getForDiver(diverId), hasLength(1));
    },
  );

  test('partial same-source reads preserve omitted measurements', () async {
    health.measurements = [
      measurement('bodyMass:sample-1'),
      measurement('bodyMass:sample-2'),
    ];
    final start = measuredAt.subtract(const Duration(days: 1));
    final end = measuredAt.add(const Duration(days: 1));
    await importer.run(diverId: diverId, start: start, end: end);

    health.measurements = [measurement('bodyMass:sample-1')];
    await importer.run(diverId: diverId, start: start, end: end);

    expect(await repository.getForDiver(diverId), hasLength(2));
  });

  test('unknown stored measurement types fall back to body mass', () async {
    await db
        .into(db.diverHealthMeasurements)
        .insert(
          DiverHealthMeasurementsCompanion.insert(
            id: '$diverId:futureType:sample-1',
            diverId: diverId,
            measurementType: 'futureType',
            value: 82,
            canonicalUnit: 'kg',
            sourceUnit: 'kg',
            measuredAt: measuredAt.millisecondsSinceEpoch,
            endedAt: measuredAt.millisecondsSinceEpoch,
            sourceId: 'scale-source',
            sourceName: 'Example Scale',
            sourceDeviceId: 'watch-device',
            createdAt: measuredAt.millisecondsSinceEpoch,
            updatedAt: measuredAt.millisecondsSinceEpoch,
          ),
        );

    final rows = await repository.getForDiver(diverId);

    expect(rows.single.type, HealthBodyMeasurementType.bodyMass);
  });

  test('rethrows a storage failure from the public upsert path', () async {
    await db.close();

    await expectLater(
      repository.upsertFromHealth(
        diverId: diverId,
        measurements: [measurement('bodyMass:sample-1')],
      ),
      throwsA(anything),
    );
  });

  test('watchChanges emits for a successful upsert', () async {
    final nextChange = expectLater(repository.watchChanges().first, completes);

    await repository.upsertFromHealth(
      diverId: diverId,
      measurements: [measurement('bodyMass:sample-1')],
    );

    await nextChange;
  });
}
