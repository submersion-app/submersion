import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/features/dive_import/domain/entities/health_body_measurement.dart';
import 'package:submersion/features/divers/data/repositories/diver_health_measurement_repository.dart';

import '../../../helpers/test_database.dart';

void main() {
  late DiverHealthMeasurementRepository measurements;

  setUp(() async {
    final db = await setUpTestDatabase();
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'diver-1',
            name: 'Tester',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    measurements = DiverHealthMeasurementRepository(db);
  });

  tearDown(tearDownTestDatabase);

  test(
    'body measurements export, upsert, enumerate and delete through sync',
    () async {
      final at = DateTime.utc(2026, 12, 20, 8);
      await measurements.upsertFromHealth(
        diverId: 'diver-1',
        measurements: [
          HealthBodyMeasurement(
            id: 'bodyMass:sample-1',
            type: HealthBodyMeasurementType.bodyMass,
            value: 82,
            canonicalUnit: 'kg',
            sourceUnit: 'kg',
            measuredAt: at,
            endedAt: at,
            sourceId: 'scale-1',
            sourceName: 'Scale',
            sourceDeviceId: 'watch-1',
          ),
        ],
      );

      final serializer = SyncDataSerializer();
      final json = await serializer.fetchRecord(
        'diverHealthMeasurements',
        'diver-1:bodyMass:sample-1',
      );
      expect(json, isNotNull);
      expect((await serializer.recordIdsFor('diverHealthMeasurements')), {
        'diver-1:bodyMass:sample-1',
      });

      final exported = await serializer.exportData(
        deviceId: 'device-1',
        deletions: const [],
      );
      expect(exported.data.diverHealthMeasurements, [json]);

      await serializer.deleteRecord(
        'diverHealthMeasurements',
        'diver-1:bodyMass:sample-1',
      );
      expect(
        await serializer.fetchRecord(
          'diverHealthMeasurements',
          json!['id'] as String,
        ),
        isNull,
      );

      await serializer.upsertRecord('diverHealthMeasurements', json);
      expect(
        (await serializer.fetchRecord(
          'diverHealthMeasurements',
          'diver-1:bodyMass:sample-1',
        ))?['sourceName'],
        'Scale',
      );
    },
  );
}
