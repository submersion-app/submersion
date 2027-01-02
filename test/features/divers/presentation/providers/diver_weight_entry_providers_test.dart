import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_import/domain/entities/health_body_measurement.dart';
import 'package:submersion/features/divers/data/repositories/diver_health_measurement_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver_health_measurement.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/domain/entities/diver_weight_entry.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_weight_entry_providers.dart';

void main() {
  DiverWeightEntry entry(
    String id,
    DateTime at, {
    double? heightCm,
    double? bodyFatPercent,
  }) => DiverWeightEntry(
    id: id,
    diverId: 'diver-1',
    measuredAt: at,
    weightKg: 80,
    heightCm: heightCm,
    bodyFatPercent: bodyFatPercent,
    createdAt: at,
    updatedAt: at,
  );

  ProviderContainer containerWith(List<DiverWeightEntry> entries) {
    final c = ProviderContainer(
      overrides: [
        diverWeightEntriesProvider.overrideWith((ref) async => entries),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test(
    'latestDiverHeightProvider skips newer entries without a height',
    () async {
      final c = containerWith([
        entry('w3', DateTime(2026, 8, 1)),
        entry('w2', DateTime(2026, 7, 1), heightCm: 180),
        entry('w1', DateTime(2026, 6, 1), heightCm: 170),
      ]);
      expect(await c.read(latestDiverHeightProvider.future), 180);
    },
  );

  test('latestDiverHeightProvider skips implausible stored heights', () async {
    final c = containerWith([
      entry('w2', DateTime(2026, 7, 1), heightCm: 1750),
      entry('w1', DateTime(2026, 6, 1), heightCm: 175),
    ]);
    expect(await c.read(latestDiverHeightProvider.future), 175);
  });

  test(
    'latestDiverHeightProvider is null when no entry records a height',
    () async {
      final c = containerWith([entry('w1', DateTime(2026, 6, 1))]);
      expect(await c.read(latestDiverHeightProvider.future), isNull);
    },
  );

  test('latestDiverWeightProvider still returns the newest entry', () async {
    final c = containerWith([
      entry('w2', DateTime(2026, 7, 1)),
      entry('w1', DateTime(2026, 6, 1), heightCm: 170),
    ]);
    expect((await c.read(latestDiverWeightProvider.future))?.id, 'w2');
  });

  test('newer imported body mass becomes the effective weight', () async {
    final measuredAt = DateTime(2026, 8, 1);
    final imported = DiverHealthMeasurement(
      id: 'health-weight',
      diverId: 'diver-1',
      type: HealthBodyMeasurementType.bodyMass,
      value: 82,
      canonicalUnit: 'kg',
      sourceUnit: 'kg',
      measuredAt: measuredAt,
      endedAt: measuredAt,
      sourceId: 'sample',
      sourceName: 'Apple Watch',
      sourceDeviceId: 'watch',
      createdAt: measuredAt,
      updatedAt: measuredAt,
    );
    final c = ProviderContainer(
      overrides: [
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'diver-1'),
        diverWeightEntriesProvider.overrideWith((ref) async => const []),
        diverHealthMeasurementRepositoryProvider.overrideWithValue(
          _FakeHealthRepository(imported),
        ),
      ],
    );
    addTearDown(c.dispose);

    final result = await c.read(latestDiverWeightProvider.future);
    expect(result?.id, 'health:health-weight');
    expect(result?.weightKg, 82);
    expect(result?.sourceName, 'Apple Watch');
  });

  test('imported height and body fat are selected independently', () async {
    final at = DateTime(2026, 8, 1);
    final c = ProviderContainer(
      overrides: [
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'diver-1'),
        diverWeightEntriesProvider.overrideWith((ref) async => const []),
        diverHealthMeasurementRepositoryProvider.overrideWithValue(
          _FakeHealthRepository(
            null,
            values: {
              HealthBodyMeasurementType.height: _measurement(
                HealthBodyMeasurementType.height,
                180,
                at,
              ),
              HealthBodyMeasurementType.bodyFatPercentage: _measurement(
                HealthBodyMeasurementType.bodyFatPercentage,
                22,
                at,
              ),
              HealthBodyMeasurementType.leanBodyMass: _measurement(
                HealthBodyMeasurementType.leanBodyMass,
                65,
                at,
              ),
            },
          ),
        ),
      ],
    );
    addTearDown(c.dispose);

    expect(await c.read(latestDiverHeightProvider.future), 180);
    expect(await c.read(latestDiverBodyFatProvider.future), 22);
    expect(await c.read(latestDiverLeanBodyMassProvider.future), 65);
  });

  test('manual values win when imported measurements are older', () async {
    final manualAt = DateTime(2026, 8, 2);
    final importedAt = DateTime(2026, 8, 1);
    final c = ProviderContainer(
      overrides: [
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'diver-1'),
        diverWeightEntriesProvider.overrideWith(
          (ref) async => [
            entry('manual', manualAt, heightCm: 181, bodyFatPercent: 21),
          ],
        ),
        diverHealthMeasurementRepositoryProvider.overrideWithValue(
          _FakeHealthRepository(
            _measurement(HealthBodyMeasurementType.bodyMass, 82, importedAt),
            values: {
              HealthBodyMeasurementType.height: _measurement(
                HealthBodyMeasurementType.height,
                180,
                importedAt,
              ),
              HealthBodyMeasurementType.bodyFatPercentage: _measurement(
                HealthBodyMeasurementType.bodyFatPercentage,
                22,
                importedAt,
              ),
            },
          ),
        ),
      ],
    );
    addTearDown(c.dispose);

    expect((await c.read(latestDiverWeightProvider.future))?.weightKg, 80);
    expect(await c.read(latestDiverHeightProvider.future), 181);
    expect(await c.read(latestDiverBodyFatProvider.future), 21);
  });

  test(
    'manual values win over imported measurements on the same day',
    () async {
      final manualAt = DateTime(2026, 8, 2, 18);
      final importedAt = DateTime(2026, 8, 2, 8);
      final c = ProviderContainer(
        overrides: [
          validatedCurrentDiverIdProvider.overrideWith(
            (ref) async => 'diver-1',
          ),
          diverWeightEntriesProvider.overrideWith(
            (ref) async => [
              entry('manual', manualAt, heightCm: 181, bodyFatPercent: 21),
            ],
          ),
          diverHealthMeasurementRepositoryProvider.overrideWithValue(
            _FakeHealthRepository(
              _measurement(HealthBodyMeasurementType.bodyMass, 82, importedAt),
              values: {
                HealthBodyMeasurementType.height: _measurement(
                  HealthBodyMeasurementType.height,
                  180,
                  importedAt,
                ),
                HealthBodyMeasurementType.bodyFatPercentage: _measurement(
                  HealthBodyMeasurementType.bodyFatPercentage,
                  22,
                  importedAt,
                ),
              },
            ),
          ),
        ],
      );
      addTearDown(c.dispose);

      expect((await c.read(latestDiverWeightProvider.future))?.weightKg, 80);
      expect(await c.read(latestDiverHeightProvider.future), 181);
      expect(await c.read(latestDiverBodyFatProvider.future), 21);
    },
  );

  test(
    'implausible imported values do not replace valid manual values',
    () async {
      final at = DateTime(2026, 8, 1);
      final c = ProviderContainer(
        overrides: [
          validatedCurrentDiverIdProvider.overrideWith(
            (ref) async => 'diver-1',
          ),
          diverWeightEntriesProvider.overrideWith(
            (ref) async => [
              entry('manual', at, heightCm: 181, bodyFatPercent: 21),
            ],
          ),
          diverHealthMeasurementRepositoryProvider.overrideWithValue(
            _FakeHealthRepository(
              _measurement(HealthBodyMeasurementType.bodyMass, 82, at),
              values: {
                HealthBodyMeasurementType.height: _measurement(
                  HealthBodyMeasurementType.height,
                  1810,
                  at.add(const Duration(days: 1)),
                ),
                HealthBodyMeasurementType.bodyFatPercentage: _measurement(
                  HealthBodyMeasurementType.bodyFatPercentage,
                  210,
                  at.add(const Duration(days: 1)),
                ),
              },
            ),
          ),
        ],
      );
      addTearDown(c.dispose);

      expect(await c.read(latestDiverHeightProvider.future), 181);
      expect(await c.read(latestDiverBodyFatProvider.future), 21);
    },
  );

  group('body fat, sex and age (issue #4525)', () {
    test('the latest body fat carries forward past an entry without '
        'one', () async {
      final c = containerWith([
        entry('w3', DateTime(2026, 8, 1)),
        entry('w2', DateTime(2026, 7, 1), bodyFatPercent: 22.5),
        entry('w1', DateTime(2026, 6, 1), bodyFatPercent: 25),
      ]);
      expect(await c.read(latestDiverBodyFatProvider.future), 22.5);
    });

    test('an implausible stored body fat is skipped', () async {
      final c = containerWith([
        entry('w2', DateTime(2026, 7, 1), bodyFatPercent: 225),
        entry('w1', DateTime(2026, 6, 1), bodyFatPercent: 25),
      ]);
      expect(await c.read(latestDiverBodyFatProvider.future), 25);
    });

    test('the latest body fat is null when no entry has one', () async {
      final c = containerWith([entry('w1', DateTime(2026, 6, 1))]);
      expect(await c.read(latestDiverBodyFatProvider.future), isNull);
    });

    ProviderContainer containerFor(Diver? diver) {
      final c = ProviderContainer(
        overrides: [currentDiverProvider.overrideWith((ref) async => diver)],
      );
      addTearDown(c.dispose);
      return c;
    }

    Diver diver({DiverSex? sex, int? birthYear}) => Diver(
      id: 'diver-1',
      name: 'Tester',
      sex: sex,
      birthYear: birthYear,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    test('the body profile is the current diver\'s sex and age', () async {
      final birthYear = DateTime.now().year - 42;
      final c = containerFor(diver(sex: DiverSex.female, birthYear: birthYear));
      final profile = await c.read(diverBodyProfileProvider.future);
      expect(profile.sex, DiverSex.female);
      expect(profile.ageYears, 42);
    });

    test(
      'the body profile is empty without a diver or their details',
      () async {
        for (final d in [null, diver()]) {
          final profile = await containerFor(
            d,
          ).read(diverBodyProfileProvider.future);
          expect(profile.sex, isNull);
          expect(profile.ageYears, isNull);
        }
      },
    );

    test('a child\'s birth year gives no age', () async {
      final c = containerFor(diver(birthYear: DateTime.now().year - 10));
      expect((await c.read(diverBodyProfileProvider.future)).ageYears, isNull);
    });
  });
}

DiverHealthMeasurement _measurement(
  HealthBodyMeasurementType type,
  double value,
  DateTime at,
) => DiverHealthMeasurement(
  id: type.name,
  diverId: 'diver-1',
  type: type,
  value: value,
  canonicalUnit: type == HealthBodyMeasurementType.bodyFatPercentage
      ? '%'
      : 'kg',
  sourceUnit: 'Apple Health',
  measuredAt: at,
  endedAt: at,
  sourceId: type.name,
  sourceName: 'Apple Watch',
  sourceDeviceId: 'watch',
  createdAt: at,
  updatedAt: at,
);

class _FakeHealthRepository extends DiverHealthMeasurementRepository {
  _FakeHealthRepository(this.bodyMass, {this.values = const {}});

  final DiverHealthMeasurement? bodyMass;
  final Map<HealthBodyMeasurementType, DiverHealthMeasurement> values;

  @override
  Stream<void> watchChanges() => const Stream<void>.empty();

  @override
  Future<DiverHealthMeasurement?> latest(
    String diverId,
    HealthBodyMeasurementType type, {
    bool Function(double value)? isPlausible,
  }) async {
    final measurement = type == HealthBodyMeasurementType.bodyMass
        ? bodyMass
        : values[type];
    if (measurement == null ||
        (isPlausible != null && !isPlausible(measurement.value))) {
      return null;
    }
    return measurement;
  }
}
