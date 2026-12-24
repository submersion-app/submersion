import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/legend_candidates.dart';

void main() {
  group('sortTankIdsByGas', () {
    test('sorts ids by gas, with unknown ids last in the order given', () {
      const tanks = [
        DiveTank(id: 'o2', gasMix: GasMix(o2: 100)),
        DiveTank(id: 'air', order: 1),
      ];
      expect(sortTankIdsByGas(['x2', 'o2', 'x1', 'air'], tanks), [
        'air',
        'o2',
        'x2',
        'x1',
      ]);
    });

    test('the same gas keeps the stored order', () {
      const tanks = [DiveTank(id: 't2', order: 1), DiveTank(id: 't1')];
      expect(sortTankIdsByGas(['t2', 't1'], tanks), ['t1', 't2']);
    });

    test('without cylinders the ids stay as given', () {
      expect(sortTankIdsByGas(['b', 'a'], null), ['b', 'a']);
    });

    const right = DiveTank(id: 'right', role: TankRole.sidemountRight);
    const left = DiveTank(id: 'left', role: TankRole.sidemountLeft);

    test('ties on order keep the dive list order (#5500)', () {
      // Map key order put the left cylinder first; the card lists it second.
      expect(sortTankIdsByGas(['left', 'right'], const [right, left]), [
        'right',
        'left',
      ]);
    });
  });

  group('tankFallbackColor', () {
    test('cycles through the palette', () {
      expect(tankFallbackColor(0), tankFallbackColor(6));
      expect(tankFallbackColor(1), isNot(tankFallbackColor(2)));
    });
  });
}
