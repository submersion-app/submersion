import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:mockito/mockito.dart';
import 'package:submersion/features/dive_import/data/services/healthkit_service.dart';
import 'package:submersion/features/dive_import/domain/entities/health_body_measurement.dart';

import 'healthkit_service_test.mocks.dart';

void main() {
  late MockHealth health;
  late HealthKitService service;

  setUp(() {
    health = MockHealth();
    service = HealthKitService(health: health, isPlatformSupported: true);
  });

  HealthDataPoint point(
    HealthDataType type,
    double value,
    HealthDataUnit unit,
    DateTime at, {
    String uuid = 'sample-1',
    HealthValue? healthValue,
  }) => HealthDataPoint(
    uuid: uuid,
    value: healthValue ?? NumericHealthValue(numericValue: value),
    type: type,
    unit: unit,
    dateFrom: at,
    dateTo: at,
    sourcePlatform: HealthPlatformType.appleHealth,
    sourceDeviceId: 'watch-device',
    sourceId: 'com.example.scale',
    sourceName: 'Example Scale',
    deviceModel: 'Watch',
  );

  void answer(HealthDataType type, List<HealthDataPoint> points) => when(
    health.getHealthDataFromTypes(
      types: [type],
      startTime: anyNamed('startTime'),
      endTime: anyNamed('endTime'),
    ),
  ).thenAnswer((_) async => points);

  test('reads all four body types and normalizes values', () async {
    final at = DateTime.utc(2026, 12, 20, 8);
    answer(HealthDataType.WEIGHT, [
      point(HealthDataType.WEIGHT, 176.0, HealthDataUnit.POUND, at),
    ]);
    answer(HealthDataType.BODY_FAT_PERCENTAGE, [
      point(
        HealthDataType.BODY_FAT_PERCENTAGE,
        0.22,
        HealthDataUnit.PERCENT,
        at,
      ),
    ]);
    answer(HealthDataType.HEIGHT, [
      point(HealthDataType.HEIGHT, 1.8, HealthDataUnit.METER, at),
    ]);
    answer(HealthDataType.LEAN_BODY_MASS, [
      point(HealthDataType.LEAN_BODY_MASS, 70, HealthDataUnit.KILOGRAM, at),
    ]);

    final result = await service.fetchBodyMeasurements(
      start: at.subtract(const Duration(days: 1)),
      end: at.add(const Duration(days: 1)),
    );

    expect(result, hasLength(4));
    expect(
      result
          .singleWhere((m) => m.type == HealthBodyMeasurementType.bodyMass)
          .value,
      closeTo(79.83226, 0.00001),
    );
    expect(
      result
          .singleWhere((m) => m.type == HealthBodyMeasurementType.height)
          .value,
      180,
    );
    expect(
      result
          .singleWhere(
            (m) => m.type == HealthBodyMeasurementType.bodyFatPercentage,
          )
          .value,
      22,
    );
    final leanMass = result.singleWhere(
      (m) => m.type == HealthBodyMeasurementType.leanBodyMass,
    );
    expect(leanMass.value, 70);
    expect(leanMass.canonicalUnit, 'kg');
    expect(result.every((m) => m.id == '${m.type.name}:sample-1'), isTrue);
    expect(result.first.sourceName, 'Example Scale');
    expect(result.first.measuredAt, at);
  });

  test('normalizes imperial height units', () async {
    final at = DateTime.utc(2026, 12, 20, 8);
    answer(HealthDataType.HEIGHT, [
      point(
        HealthDataType.HEIGHT,
        70,
        HealthDataUnit.INCH,
        at,
        uuid: 'height-inches',
      ),
      point(
        HealthDataType.HEIGHT,
        6,
        HealthDataUnit.FOOT,
        at,
        uuid: 'height-feet',
      ),
    ]);

    final result = await service.fetchBodyMeasurements(
      start: at.subtract(const Duration(days: 1)),
      end: at.add(const Duration(days: 1)),
    );

    expect(result.map((m) => m.value), [182.88, 177.8]);
  });

  test('requests only the four body-composition read types', () async {
    when(health.configure()).thenAnswer((_) async {});
    when(
      health.requestAuthorization(any, permissions: anyNamed('permissions')),
    ).thenAnswer((_) async => true);

    expect(await service.requestBodyCompositionPermissions(), isTrue);

    final requested =
        verify(
              health.requestAuthorization(
                captureAny,
                permissions: anyNamed('permissions'),
              ),
            ).captured.single
            as List<HealthDataType>;
    expect(
      requested,
      containsAll([
        HealthDataType.WEIGHT,
        HealthDataType.BODY_FAT_PERCENTAGE,
        HealthDataType.HEIGHT,
        HealthDataType.LEAN_BODY_MASS,
      ]),
    );
    expect(requested, hasLength(4));
  });

  test('body-composition permission failures are reported as false', () async {
    when(health.configure()).thenThrow(StateError('HealthKit unavailable'));
    expect(await service.requestBodyCompositionPermissions(), isFalse);

    when(health.configure()).thenAnswer((_) async {});
    when(
      health.requestAuthorization(any, permissions: anyNamed('permissions')),
    ).thenThrow(StateError('authorization failed'));
    expect(await service.requestBodyCompositionPermissions(), isFalse);
  });

  test('unsupported platforms skip body-composition reads', () async {
    final unsupported = HealthKitService(
      health: health,
      isPlatformSupported: false,
    );

    expect(
      await unsupported.fetchBodyMeasurements(
        start: DateTime.utc(2026),
        end: DateTime.utc(2026, 1, 2),
      ),
      isEmpty,
    );
    expect(await unsupported.requestBodyCompositionPermissions(), isFalse);
  });

  test(
    'unavailable HealthKit skips body-composition reads and permissions',
    () async {
      final unavailable = HealthKitService(
        health: health,
        isPlatformSupported: true,
        healthDataAvailable: () async => false,
      );

      expect(
        await unavailable.fetchBodyMeasurements(
          start: DateTime.utc(2026),
          end: DateTime.utc(2026, 1, 2),
        ),
        isEmpty,
      );
      expect(await unavailable.requestBodyCompositionPermissions(), isFalse);
      verifyNever(health.configure());
    },
  );

  test(
    'skips nonnumeric samples and isolates a failed body-type read',
    () async {
      final at = DateTime.utc(2026, 12, 20, 8);
      answer(HealthDataType.WEIGHT, [
        point(
          HealthDataType.WEIGHT,
          0,
          HealthDataUnit.KILOGRAM,
          at,
          healthValue: HealthValue(),
        ),
      ]);
      when(
        health.getHealthDataFromTypes(
          types: [HealthDataType.BODY_FAT_PERCENTAGE],
          startTime: anyNamed('startTime'),
          endTime: anyNamed('endTime'),
        ),
      ).thenThrow(StateError('body fat unavailable'));

      final result = await service.fetchBodyMeasurements(
        start: at.subtract(const Duration(days: 1)),
        end: at.add(const Duration(days: 1)),
      );

      expect(result, isEmpty);
    },
  );
}
