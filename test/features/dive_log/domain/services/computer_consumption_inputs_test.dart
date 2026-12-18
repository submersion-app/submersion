import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/services/computer_consumption_inputs.dart';

void main() {
  final now = DateTime(2026, 12, 18);

  DiveTank tank(
    String id, {
    String? computerId,
    List<String>? sharedComputerIds,
    TankRole role = TankRole.backGas,
  }) => DiveTank(
    id: id,
    role: role,
    computerId: computerId,
    sharedComputerIds: sharedComputerIds,
    startPressure: 200,
    endPressure: 100,
  );

  List<TankPressurePoint> series(String tankId, double from) => [
    TankPressurePoint(tankId: tankId, timestamp: 0, pressure: from),
    TankPressurePoint(tankId: tankId, timestamp: 600, pressure: from - 50),
  ];

  GasSwitchWithTank switchTo(String tankId, int t, String? computerId) =>
      GasSwitchWithTank(
        gasSwitch: GasSwitch(
          id: '$tankId-$t-$computerId',
          diveId: 'd',
          timestamp: t,
          tankId: tankId,
          computerId: computerId,
          createdAt: now,
        ),
        tankName: tankId,
        gasMix: 'mix',
        o2Fraction: 0.21,
      );

  test('a cylinder only another computer logged joins the view '
      'on its logged pressures and its dive series (#5810)', () {
    final right = tank('right', computerId: 'a', role: TankRole.sidemountRight);
    final left = tank('left', computerId: 'b', role: TankRole.sidemountLeft);

    final inputs = computerConsumptionInputs(
      tanks: [right, left],
      computerId: 'a',
      gasSwitches: const [],
      ownPressures: {'right': series('right', 205)},
      divePressures: {
        'right': series('right', 999),
        'left': series('left', 205),
      },
    );

    expect(inputs.tanks.map((t) => t.id), ['right', 'left']);
    // Its own series shapes the right side, the logged pair the left.
    expect(inputs.tanks.first.startPressure, isNull);
    expect(inputs.tanks.last.startPressure, 200);
    expect(inputs.tankPressures['right']!.first.pressure, 205);
    expect(inputs.tankPressures['left']!.first.pressure, 205);
  });

  test('a cylinder in view with no own series keeps its logged pressures', () {
    final inputs = computerConsumptionInputs(
      tanks: [
        tank('shared', sharedComputerIds: const ['b'], computerId: 'a'),
      ],
      computerId: 'b',
      gasSwitches: const [],
      ownPressures: const {},
      divePressures: {'shared': series('shared', 200)},
    );

    expect(inputs.tanks.single.startPressure, 200);
    // The primary's series on a shared cylinder is not this computer's.
    expect(inputs.tankPressures, isEmpty);
  });

  test('switches: the view\'s own, and every switch of the computers '
      'whose cylinders joined it', () {
    final back = tank('back', sharedComputerIds: const ['b'], computerId: 'a');
    final stage = tank(
      'stage',
      computerId: 'a',
      role: TankRole.stage,
    ).copyWith(gasMix: const GasMix(o2: 50));
    final mine = tank('mine', computerId: 'b', role: TankRole.stage);
    final gone = tank('gone', computerId: 'c', role: TankRole.stage);

    final inputs = computerConsumptionInputs(
      tanks: [back, stage, mine],
      computerId: 'b',
      gasSwitches: [
        switchTo('mine', 100, 'b'),
        switchTo('stage', 300, 'a'),
        switchTo('back', 600, 'a'),
        switchTo('back', 601, null),
        switchTo(gone.id, 700, 'c'),
      ],
      ownPressures: const {},
      divePressures: const {},
    );

    expect(inputs.gasSwitches.map((s) => s.gasSwitch.id), [
      'mine-100-b',
      'stage-300-a',
      'back-600-a',
      'back-601-null',
    ]);
  });

  test('a view of every cylinder takes only its own switches', () {
    final back = tank('back', sharedComputerIds: const ['b'], computerId: 'a');

    final inputs = computerConsumptionInputs(
      tanks: [back],
      computerId: 'b',
      gasSwitches: [switchTo('back', 100, 'a'), switchTo('back', 200, 'b')],
      ownPressures: const {},
      divePressures: const {},
    );

    expect(inputs.gasSwitches.map((s) => s.gasSwitch.id), ['back-200-b']);
  });

  test('another computer\'s unmerged copy of a cylinder in view stays '
      'out, with its switches', () {
    final back = tank('back', sharedComputerIds: const ['b'], computerId: 'a');
    final decoA = tank('decoA', computerId: 'a', role: TankRole.deco);
    final decoB = tank('decoB', computerId: 'b', role: TankRole.deco);

    final inputs = computerConsumptionInputs(
      tanks: [back, decoA, decoB],
      computerId: 'b',
      gasSwitches: [switchTo('decoA', 1200, 'a'), switchTo('decoB', 1210, 'b')],
      ownPressures: const {},
      divePressures: {'decoA': series('decoA', 200)},
    );

    expect(inputs.tanks.map((t) => t.id), ['back', 'decoB']);
    expect(inputs.gasSwitches.map((s) => s.gasSwitch.id), ['decoB-1210-b']);
    expect(inputs.tankPressures, isEmpty);
  });

  test('one transmitter is one cylinder, whatever gas or role each computer '
      'gave it', () {
    final right = tank(
      'right',
      computerId: 'a',
      role: TankRole.sidemountRight,
    ).copyWith(transmitterSerial: '277194');
    final copy = tank(
      'copy',
      computerId: 'b',
      role: TankRole.sidemountLeft,
    ).copyWith(transmitterSerial: '277194', gasMix: const GasMix(o2: 32));

    final inputs = computerConsumptionInputs(
      tanks: [right, copy],
      computerId: 'a',
      gasSwitches: const [],
      ownPressures: const {},
      divePressures: const {},
    );

    expect(inputs.tanks.map((t) => t.id), ['right']);
  });

  test('two transmitters are two cylinders, whatever else they share', () {
    final right = tank(
      'right',
      computerId: 'a',
    ).copyWith(transmitterSerial: '1');
    final other = tank(
      'other',
      computerId: 'b',
    ).copyWith(transmitterSerial: '2');

    final inputs = computerConsumptionInputs(
      tanks: [right, other],
      computerId: 'a',
      gasSwitches: const [],
      ownPressures: const {},
      divePressures: const {},
    );

    expect(inputs.tanks.map((t) => t.id), ['right', 'other']);
  });

  test('cylindersOnlyOthersLogged names the ones the computer never saw', () {
    expect(
      cylindersOnlyOthersLogged([
        tank('mine', computerId: 'a'),
        tank('dive'),
        tank('shared', computerId: 'b', sharedComputerIds: const ['a']),
        tank('theirs', computerId: 'b'),
      ], 'a'),
      {'theirs'},
    );
  });
}
