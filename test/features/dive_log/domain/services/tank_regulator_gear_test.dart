import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/tank_regulator_gear.dart';

/// The regulators a tank edit newly chose, which join the dive's gear
/// (issue #5508).
void main() {
  const a = DiveTank(id: 'a');
  const b = DiveTank(id: 'b', order: 1);

  test('a regulator chosen on a tank is new', () {
    expect(
      regulatorsNewlyOnTanks(
        [a],
        [
          a.withRegulators(['reg']),
        ],
      ),
      ['reg'],
    );
  });

  test('extras count, in order, each once', () {
    expect(
      regulatorsNewlyOnTanks(
        [a, b],
        [
          a.withRegulators(['r1', 'r2']),
          b.withRegulators(['r2', 'r3']),
        ],
      ),
      ['r1', 'r2', 'r3'],
    );
  });

  test('a regulator the tanks already had is not new', () {
    final before = [
      a.withRegulators(['reg']),
    ];
    expect(regulatorsNewlyOnTanks(before, before), isEmpty);
    expect(
      regulatorsNewlyOnTanks(before, [before.single.copyWith(endPressure: 50)]),
      isEmpty,
    );
  });

  test('a regulator moved to another tank is not new', () {
    expect(
      regulatorsNewlyOnTanks(
        [
          a.withRegulators(['reg']),
          b,
        ],
        [
          a,
          b.withRegulators(['reg']),
        ],
      ),
      isEmpty,
    );
  });

  test('a regulator taken off adds nothing', () {
    expect(
      regulatorsNewlyOnTanks(
        [
          a.withRegulators(['reg']),
        ],
        [a],
      ),
      isEmpty,
    );
  });
}
