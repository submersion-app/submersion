import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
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

  group('another computer\'s switches (xhigh review)', () {
    final back = tank('back', sharedComputerIds: const ['b'], computerId: 'a');
    final deco = tank(
      'deco',
      sharedComputerIds: const ['b'],
      computerId: 'a',
      role: TankRole.deco,
    ).copyWith(gasMix: const GasMix(o2: 50));
    final stage = tank(
      'stage',
      computerId: 'a',
      role: TankRole.stage,
    ).copyWith(gasMix: const GasMix(o2: 32));

    test('only its stint on a cylinder the view never saw counts, not its '
        'switches to cylinders the view logged itself', () {
      final inputs = computerConsumptionInputs(
        tanks: [back, deco, stage],
        computerId: 'b',
        gasSwitches: [
          switchTo('stage', 600, 'a'),
          switchTo('back', 900, 'a'),
          switchTo('deco', 1200, 'b'),
          switchTo('deco', 1210, 'a'),
          switchTo('back', 1500, 'b'),
          switchTo('back', 1510, 'a'),
        ],
        ownPressures: const {},
        divePressures: const {},
      );

      expect(inputs.gasSwitches.map((s) => s.gasSwitch.id), [
        'stage-600-a',
        'back-900-a',
        'deco-1200-b',
        'back-1500-b',
      ]);
    });

    test(
      'a switch back onto an unmerged copy lands on the cylinder in view',
      () {
        final backA = tank('backA', computerId: 'a');
        final backB = tank('backB', computerId: 'b');

        final inputs = computerConsumptionInputs(
          tanks: [backA, stage, backB],
          computerId: 'b',
          gasSwitches: [
            switchTo('stage', 600, 'a'),
            switchTo('backA', 900, 'a'),
          ],
          ownPressures: const {},
          divePressures: const {},
        );

        expect(inputs.tanks.map((t) => t.id), ['stage', 'backB']);
        expect(
          [
            for (final s in inputs.gasSwitches)
              (s.gasSwitch.timestamp, s.gasSwitch.tankId),
          ],
          [(600, 'stage'), (900, 'backB')],
        );
      },
    );

    test('two computers\' copies of one cylinder the view never saw count '
        'once', () {
      final stageC = tank(
        'stageC',
        computerId: 'c',
        role: TankRole.stage,
      ).copyWith(gasMix: const GasMix(o2: 50));
      final stageD = tank(
        'stageD',
        computerId: 'd',
        role: TankRole.stage,
      ).copyWith(gasMix: const GasMix(o2: 50));

      final inputs = computerConsumptionInputs(
        tanks: [
          tank('own', computerId: 'a'),
          stageC,
          stageD,
        ],
        computerId: 'a',
        gasSwitches: [switchTo('stageD', 600, 'd')],
        ownPressures: const {},
        divePressures: const {},
      );

      expect(inputs.tanks.map((t) => t.id), ['own', 'stageC']);
      expect(
        [for (final s in inputs.gasSwitches) s.gasSwitch.tankId],
        ['stageC'],
      );
    });

    test('the cylinders keep the dive\'s order, a cleared one included', () {
      final inputs = computerConsumptionInputs(
        tanks: [stage, back, deco],
        computerId: 'b',
        gasSwitches: const [],
        ownPressures: {'deco': series('deco', 200)},
        divePressures: const {},
      );

      expect(inputs.tanks.map((t) => t.id), ['stage', 'back', 'deco']);
      expect(inputs.tanks.last.startPressure, isNull);
    });

    test('a switch landing on a twin carries the twin\'s name and mix', () {
      final backA = tank(
        'backA',
        computerId: 'a',
      ).copyWith(name: 'Tank 1', transmitterSerial: '5');
      final backB = tank('backB', computerId: 'b').copyWith(
        name: 'Back gas',
        transmitterSerial: '5',
        gasMix: const GasMix(o2: 32),
      );

      final inputs = computerConsumptionInputs(
        tanks: [backA, stage, backB],
        computerId: 'b',
        gasSwitches: [switchTo('stage', 600, 'a'), switchTo('backA', 900, 'a')],
        ownPressures: const {},
        divePressures: const {},
      );

      final landed = inputs.gasSwitches.last;
      expect(landed.gasSwitch.tankId, 'backB');
      expect(landed.tankName, 'Back gas');
      expect(landed.o2Fraction, closeTo(0.32, 1e-9));
    });

    test('one cylinder in view is the twin of one row per recording', () {
      // Independent doubles on the other computer, neither merged: one is
      // the view's cylinder again, the other a second cylinder.
      final a1 = tank('a1', computerId: 'a');
      final a2 = tank('a2', computerId: 'a');
      final b1 = tank('b1', computerId: 'b');

      final inputs = computerConsumptionInputs(
        tanks: [a1, a2, b1],
        computerId: 'b',
        gasSwitches: const [],
        ownPressures: const {},
        divePressures: const {},
      );

      expect(inputs.tanks.map((t) => t.id), ['a2', 'b1']);
    });

    test('rows whose logged pressures disagree are two cylinders', () {
      // Two air back gas cylinders, one per computer, no transmitters: one
      // ended at 100 bar, the other at 50, so consolidation kept both.
      final other = tank('other', computerId: 'a');
      final mine = tank('mine', computerId: 'b').copyWith(endPressure: 50);

      final inputs = computerConsumptionInputs(
        tanks: [other, mine],
        computerId: 'b',
        gasSwitches: const [],
        ownPressures: const {},
        divePressures: const {},
      );

      expect(inputs.tanks.map((t) => t.id), ['other', 'mine']);
    });

    const offsetProfile = SourceProfile(
      sourceId: 'source-b',
      computerId: 'b',
      isEdited: false,
      points: [DiveProfilePoint(timestamp: 5, depth: 0)],
    );

    test('another computer naming its side of a pair at the start is no '
        'switch', () {
      final right = tank(
        'right',
        computerId: 'a',
        role: TankRole.sidemountRight,
      );
      final left = tank('left', computerId: 'b', role: TankRole.sidemountLeft);

      final inputs = computerConsumptionInputs(
        tanks: [right, left],
        computerId: 'a',
        gasSwitches: [switchTo('right', 0, 'a'), switchTo('left', 5, 'b')],
        ownPressures: const {},
        divePressures: const {},
        sourceProfiles: const [offsetProfile],
      );

      expect(inputs.gasSwitches.map((s) => s.gasSwitch.id), ['right-0-a']);
    });

    test('a later switch to the other side still counts', () {
      final right = tank(
        'right',
        computerId: 'a',
        role: TankRole.sidemountRight,
      );
      final left = tank('left', computerId: 'b', role: TankRole.sidemountLeft);

      final inputs = computerConsumptionInputs(
        tanks: [right, left],
        computerId: 'a',
        gasSwitches: [
          switchTo('right', 0, 'a'),
          switchTo('left', 5, 'b'),
          switchTo('left', 620, 'b'),
        ],
        ownPressures: const {},
        divePressures: const {},
        sourceProfiles: const [offsetProfile],
      );

      expect(inputs.gasSwitches.map((s) => s.gasSwitch.id), [
        'right-0-a',
        'left-620-b',
      ]);
    });

    test('one computer\'s two cylinders on one gas stay two', () {
      // Independent doubles on the other computer: one shared with the
      // view by consolidation, the other only its own.
      final left = tank(
        'left',
        sharedComputerIds: const ['b'],
        computerId: 'a',
      );
      final right = tank('right', computerId: 'a');

      final inputs = computerConsumptionInputs(
        tanks: [left, right],
        computerId: 'b',
        gasSwitches: const [],
        ownPressures: const {},
        divePressures: const {},
      );

      expect(inputs.tanks.map((t) => t.id), ['left', 'right']);
    });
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
