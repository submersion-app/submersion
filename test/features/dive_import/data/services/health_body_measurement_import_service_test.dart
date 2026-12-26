import 'package:flutter_test/flutter_test.dart';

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

  @override
  Future<HealthPermissionStatus> permissionStatus() async => status;

  @override
  Future<List<HealthBodyMeasurement>> fetchBodyMeasurements({
    required DateTime start,
    required DateTime end,
  }) async => measurements;
}

void main() {
  late AppDatabase db;
  late DiverHealthMeasurementRepository repository;
  late _Health health;
  late HealthBodyMeasurementImportService importer;

  const diverId = 'diver-1';
  final measuredAt = DateTime.utc(2026, 12, 20, 8);

  HealthBodyMeasurement measurement(String id) => HealthBodyMeasurement(
    id: id,
    type: HealthBodyMeasurementType.bodyMass,
    value: 82,
    canonicalUnit: 'kg',
    sourceUnit: 'kg',
    measuredAt: measuredAt,
    endedAt: measuredAt,
    sourceId: 'scale-source',
    sourceName: 'Example Scale',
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
  });

  test(
    'an explicitly granted empty read reconciles deleted source rows',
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
      expect(await repository.getForDiver(diverId), isEmpty);
    },
  );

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

      await repository.removeMissingSourceRows(
        diverId: diverId,
        start: start,
        end: end,
        retainedIds: {'$diverId:bodyMass:sample-1'},
      );
      expect(await repository.getForDiver(diverId), hasLength(1));
    },
  );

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
