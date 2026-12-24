import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_gas_order.dart';

DiveTank _tank(
  String id,
  double o2,
  double he, {
  int order = 0,
  TankRole role = TankRole.backGas,
}) => DiveTank(
  id: id,
  gasMix: GasMix(o2: o2, he: he),
  order: order,
  role: role,
);

List<String> _order(List<DiveTank> tanks) => [
  for (final tank in tanks.inGasOrder) tank.id,
];

void main() {
  test('a CCR dive lists the diluent, the O2 supply, then the bailouts by '
      'O2 (issue #5806)', () {
    expect(
      _order([
        _tank('o2', 100, 0, role: TankRole.bailout),
        _tank('ean50', 50, 0, order: 1, role: TankRole.bailout),
        _tank('18/42', 18, 42, order: 2, role: TankRole.bailout),
        _tank('9/71', 9, 71, order: 3, role: TankRole.bailout),
        _tank('dil', 8, 75, order: 4, role: TankRole.diluent),
        _tank('o2supply', 100, 0, order: 5, role: TankRole.oxygenSupply),
      ]),
      ['dil', 'o2supply', '9/71', '18/42', 'ean50', 'o2'],
    );
  });

  test('a diluent richer than a bailout still comes first', () {
    expect(
      _order([
        _tank('bailout', 10, 70, role: TankRole.bailout),
        _tank('dil', 21, 35, order: 1, role: TankRole.diluent),
      ]),
      ['dil', 'bailout'],
    );
  });

  test('an open circuit dive lists the lowest O2 first', () {
    expect(
      _order([
        _tank('o2', 100, 0, role: TankRole.deco),
        _tank('21/35', 21, 35, order: 1, role: TankRole.stage),
        _tank('ean50', 50, 0, order: 2, role: TankRole.deco),
        _tank('18/45', 18, 45, order: 3),
      ]),
      ['18/45', '21/35', 'ean50', 'o2'],
    );
  });

  test('the same O2 lists the highest helium first', () {
    expect(
      _order([
        _tank('18/0', 18, 0),
        _tank('18/45', 18, 45, order: 1),
        _tank('18/60', 18, 60, order: 2),
      ]),
      ['18/60', '18/45', '18/0'],
    );
  });

  test('mixes that read the same keep stored order, so a sidemount pair '
      'does not swap on its analyses', () {
    expect(
      _order([
        _tank('left', 32.1, 0, role: TankRole.sidemountLeft),
        _tank('right', 31.8, 0, order: 1, role: TankRole.sidemountRight),
      ]),
      ['left', 'right'],
    );
    expect(
      _order([_tank('second', 18, 45.2, order: 1), _tank('first', 18, 44.9)]),
      ['first', 'second'],
    );
  });

  test('cylinders sharing a stored order keep the list order', () {
    // More than 32 items, where List.sort stops being stable.
    final ids = [for (var i = 0; i < 40; i++) 't$i'];
    expect(_order([for (final id in ids) _tank(id, 32, 0)]), ids);
  });

  test('a suit inflation bottle comes last, though argon holds no O2', () {
    expect(
      _order([
        _tank('argon', 0, 0, role: TankRole.suitInflation),
        _tank('o2', 100, 0, order: 1, role: TankRole.deco),
        _tank('air', 21, 0, order: 2),
      ]),
      ['air', 'o2', 'argon'],
    );
  });

  test('a stored mix that can be no gas sorts after the real ones', () {
    expect(
      _order([
        _tank('nan', double.nan, double.nan),
        _tank('3200', 3200, 0, order: 1),
        _tank('o2', 100, 0, order: 2),
        _tank('infinite', double.infinity, 0, order: 3),
      ]),
      ['o2', '3200', 'infinite', 'nan'],
    );
  });

  test('the list given is left as it was', () {
    final tanks = List<DiveTank>.unmodifiable([
      _tank('ean50', 50, 0),
      _tank('air', 21, 0, order: 1),
    ]);
    expect(_order(tanks), ['air', 'ean50']);
    expect([for (final t in tanks) t.id], ['ean50', 'air']);
  });
}
