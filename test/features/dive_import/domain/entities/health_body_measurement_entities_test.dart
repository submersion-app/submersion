import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_import/domain/entities/health_body_measurement.dart';
import 'package:submersion/features/divers/domain/entities/diver_health_measurement.dart';
import 'package:submersion/features/divers/domain/entities/diver_weight_entry.dart';

void main() {
  final at = DateTime.utc(2026, 12, 20, 8);

  test('HealthBodyMeasurement equality includes provenance and timestamps', () {
    final first = HealthBodyMeasurement(
      id: 'sample-1',
      type: HealthBodyMeasurementType.bodyMass,
      value: 82,
      canonicalUnit: 'kg',
      sourceUnit: 'kg',
      measuredAt: at,
      endedAt: at,
      sourceId: 'source-1',
      sourceName: 'Scale',
      sourceDeviceId: 'watch-1',
      deviceModel: 'Watch',
    );
    final equal = HealthBodyMeasurement(
      id: 'sample-1',
      type: HealthBodyMeasurementType.bodyMass,
      value: 82,
      canonicalUnit: 'kg',
      sourceUnit: 'kg',
      measuredAt: at,
      endedAt: at,
      sourceId: 'source-1',
      sourceName: 'Scale',
      sourceDeviceId: 'watch-1',
      deviceModel: 'Watch',
    );
    final changed = HealthBodyMeasurement(
      id: 'sample-1',
      type: HealthBodyMeasurementType.bodyMass,
      value: 83,
      canonicalUnit: 'kg',
      sourceUnit: 'kg',
      measuredAt: at,
      endedAt: at,
      sourceId: 'source-1',
      sourceName: 'Scale',
      sourceDeviceId: 'watch-1',
      deviceModel: 'Watch',
    );

    expect(first, equal);
    expect(first.hashCode, equal.hashCode);
    expect(first, isNot(changed));
  });

  test('diver health and weight entries compare all imported values', () {
    final health = DiverHealthMeasurement(
      id: 'diver-1:sample-1',
      diverId: 'diver-1',
      type: HealthBodyMeasurementType.height,
      value: 180,
      canonicalUnit: 'cm',
      sourceUnit: 'cm',
      measuredAt: at,
      endedAt: at,
      sourceId: 'source-1',
      sourceName: 'Scale',
      sourceDeviceId: 'watch-1',
      createdAt: at,
      updatedAt: at,
    );
    final sameHealth = DiverHealthMeasurement(
      id: 'diver-1:sample-1',
      diverId: 'diver-1',
      type: HealthBodyMeasurementType.height,
      value: 180,
      canonicalUnit: 'cm',
      sourceUnit: 'cm',
      measuredAt: at,
      endedAt: at,
      sourceId: 'source-1',
      sourceName: 'Scale',
      sourceDeviceId: 'watch-1',
      createdAt: at,
      updatedAt: at,
    );
    final weight = DiverWeightEntry(
      id: 'health:sample-1',
      diverId: 'diver-1',
      measuredAt: at,
      weightKg: 82,
      sourceKind: 'appleHealth',
      sourceId: 'source-1',
      sourceName: 'Scale',
      sourceDeviceId: 'watch-1',
      sourceUnit: 'kg',
      sourceMeasuredAt: at,
      createdAt: at,
      updatedAt: at,
    );
    final sameWeight = weight.copyWith();

    expect(health, sameHealth);
    expect(health.hashCode, sameHealth.hashCode);
    expect(weight, sameWeight);
    expect(weight.hashCode, sameWeight.hashCode);

    final cleared = weight.copyWith(
      leanBodyMassKg: null,
      sourceKind: null,
      sourceId: null,
      sourceName: null,
      sourceDeviceId: null,
      sourceUnit: null,
      sourceMeasuredAt: null,
    );
    expect(cleared.leanBodyMassKg, isNull);
    expect(cleared.sourceKind, isNull);
    expect(cleared.sourceMeasuredAt, isNull);
  });
}
