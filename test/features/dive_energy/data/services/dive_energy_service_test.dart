import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/features/dive_energy/data/repositories/dive_energy_repository.dart';
import 'package:submersion/features/dive_energy/data/services/dive_energy_service.dart';
import 'package:submersion/features/dive_energy/domain/services/dive_energy_estimator.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/divers/data/repositories/diver_weight_entry_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver_weight_entry.dart';
import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late DiveEnergyRepository energy;
  late DiverWeightEntryRepository weights;

  setUp(() async {
    db = await setUpTestDatabase();
    energy = DiveEnergyRepository(db);
    weights = DiverWeightEntryRepository(db);
    final now = DateTime(2026, 1, 1, 9);
    await db
        .into(db.divers)
        .insert(
          DiversCompanion(
            id: const Value('diver-1'),
            name: const Value('Test diver'),
            createdAt: Value(now.millisecondsSinceEpoch),
            updatedAt: Value(now.millisecondsSinceEpoch),
          ),
        );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive-1'),
            diveDateTime: Value(now.millisecondsSinceEpoch),
            createdAt: Value(now.millisecondsSinceEpoch),
            updatedAt: Value(now.millisecondsSinceEpoch),
          ),
        );
    await weights.createEntry(
      DiverWeightEntry(
        id: '',
        diverId: 'diver-1',
        measuredAt: now,
        weightKg: 70,
        createdAt: now,
        updatedAt: now,
      ),
    );
  });

  tearDown(tearDownTestDatabase);

  Dive dive({String id = 'dive-1', String? diverId = 'diver-1'}) => Dive(
    id: id,
    diverId: diverId,
    dateTime: DateTime(2026, 1, 1, 9),
    entryTime: DateTime(2026, 1, 1, 9),
    exitTime: DateTime(2026, 1, 1, 10),
  );

  test('recalculate writes an estimate using the historical weight', () async {
    final result = await DiveEnergyService(
      energy: energy,
      weights: weights,
    ).recalculate(dive());

    expect(result, isNotNull);
    expect(result!.provenance.name, 'estimated');
    expect(result.activeKilocalories, closeTo(330.75, 0.0001));
    expect(result.inputs['weightMeasuredAt'], isNotNull);
  });

  test(
    'recalculateAll skips dives without a diver or measured runtime',
    () async {
      final service = DiveEnergyService(energy: energy, weights: weights);

      expect(
        await service.recalculateAll([
          dive(),
          dive(id: 'missing-diver', diverId: null),
          Dive(
            id: 'no-runtime',
            diverId: 'diver-1',
            dateTime: DateTime(2026, 1, 1, 9),
          ),
        ]),
        1,
      );
    },
  );

  test('recalculate skips when no historical weight can estimate it', () async {
    final service = DiveEnergyService(energy: energy, weights: weights);

    expect(
      await service.recalculate(
        Dive(
          id: 'no-weight',
          diverId: 'unknown-diver',
          dateTime: DateTime(2026, 1, 1, 9),
          entryTime: DateTime(2026, 1, 1, 9),
          exitTime: DateTime(2026, 1, 10),
        ),
      ),
      isNull,
    );
  });

  test('custom estimators receive the default MET parameter', () async {
    final estimator = _FixedEstimator();
    await DiveEnergyService(
      energy: energy,
      weights: weights,
      estimator: estimator,
    ).recalculate(dive());

    expect(estimator.seenMet, MetEnergyEstimator.defaultMet);
  });

  test('uses the database weight repository by default', () async {
    final result = await DiveEnergyService(energy: energy).recalculate(dive());

    expect(result, isNotNull);
    expect(result!.activeKilocalories, closeTo(330.75, 0.0001));
  });
}

class _FixedEstimator implements DiveEnergyEstimator {
  double? seenMet;

  @override
  String get method => 'fixed';

  @override
  String get algorithmVersion => 'fixed-v1';

  @override
  EnergyEstimationResult estimate(EnergyEstimationInput input) {
    seenMet = input.met;
    return const EnergyEstimationResult.success(
      activeKilocalories: 1,
      inputs: {},
      parameters: {},
    );
  }
}
