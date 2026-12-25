import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_energy/domain/services/dive_energy_estimator.dart';

void main() {
  group('MetEnergyEstimator', () {
    test('subtracts the resting one-MET component', () {
      const estimator = MetEnergyEstimator(met: 5.5);

      final result = estimator.estimate(
        const EnergyEstimationInput(
          duration: Duration(hours: 1),
          bodyWeightKg: 70,
          met: 5.5,
        ),
      );

      expect(result.isSuccess, isTrue);
      // (5.5 - 1) * 3.5 * 70 / 200 * 60
      expect(result.activeKilocalories, closeTo(330.75, 0.0001));
      expect(result.parameters['restingMet'], 1.0);
      expect(estimator.method, 'met');
      expect(estimator.algorithmVersion, 'met-v1');
    });

    test('accepts a configurable MET value', () {
      final result = const MetEnergyEstimator().estimate(
        const EnergyEstimationInput(
          duration: Duration(minutes: 30),
          bodyWeightKg: 80,
          met: 3,
        ),
      );

      expect(result.activeKilocalories, closeTo(84, 0.0001));
      expect(result.parameters['met'], 3.0);
    });

    test('does not estimate without historical body weight', () {
      final result = const MetEnergyEstimator().estimate(
        const EnergyEstimationInput(
          duration: Duration(minutes: 45),
          bodyWeightKg: null,
        ),
      );

      expect(result.failure, EnergyEstimationFailure.missingBodyWeight);
      expect(result.activeKilocalories, isNull);
    });

    test('rejects non-positive duration and MET values', () {
      expect(
        const MetEnergyEstimator()
            .estimate(
              const EnergyEstimationInput(
                duration: Duration.zero,
                bodyWeightKg: 70,
              ),
            )
            .failure,
        EnergyEstimationFailure.missingDuration,
      );
      expect(
        const MetEnergyEstimator()
            .estimate(
              const EnergyEstimationInput(
                duration: Duration(minutes: 1),
                bodyWeightKg: 70,
                met: 1,
              ),
            )
            .failure,
        EnergyEstimationFailure.invalidInput,
      );
    });
  });
}
