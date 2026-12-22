import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/services/starting_gas_declaration.dart';

DiveTank _tank(
  String id, {
  int order = 0,
  TankRole role = TankRole.backGas,
  GasMix gasMix = const GasMix(),
}) => DiveTank(id: id, order: order, role: role, gasMix: gasMix);

GasSwitch _switch(String id, int timestamp, String tankId) => GasSwitch(
  id: id,
  diveId: 'd',
  timestamp: timestamp,
  tankId: tankId,
  createdAt: DateTime.utc(2026),
);

void main() {
  group('redundantStartingSwitchIds', () {
    test('a single-gas dive drops its starting switch (#5582)', () {
      final ids = redundantStartingSwitchIds(
        tanks: [_tank('air')],
        switches: [_switch('s', 10, 'air')],
        diveStart: 10,
      );
      expect(ids, {'s'});
    });

    test('a switch inside the grace window after a late first sample', () {
      final ids = redundantStartingSwitchIds(
        tanks: [_tank('air')],
        switches: [_switch('s', 70, 'air')],
        diveStart: 20,
      );
      expect(ids, {'s'});
    });

    test('a switch past the grace window is a real switch', () {
      final ids = redundantStartingSwitchIds(
        tanks: [_tank('air')],
        switches: [_switch('s', 61, 'air')],
        diveStart: 0,
      );
      expect(ids, isEmpty);
    });

    test('keeps the later switches of a multi-gas dive', () {
      final ids = redundantStartingSwitchIds(
        tanks: [
          _tank('back'),
          _tank(
            'deco',
            order: 1,
            role: TankRole.deco,
            gasMix: const GasMix(o2: 50),
          ),
        ],
        switches: [_switch('start', 10, 'back'), _switch('deco', 1800, 'deco')],
        diveStart: 10,
      );
      expect(ids, {'start'});
    });

    test('keeps a starting switch to a cylinder the dive would not '
        'start on without it', () {
      final ids = redundantStartingSwitchIds(
        tanks: [
          _tank('back'),
          _tank(
            'stage',
            order: 1,
            role: TankRole.stage,
            gasMix: const GasMix(o2: 32),
          ),
        ],
        switches: [_switch('start', 10, 'stage'), _switch('back', 600, 'back')],
        diveStart: 10,
      );
      expect(ids, isEmpty);
    });

    test('keeps the second sidemount cylinder named at the start', () {
      final ids = redundantStartingSwitchIds(
        tanks: [
          _tank('left', role: TankRole.sidemountLeft),
          _tank('right', order: 1, role: TankRole.sidemountRight),
        ],
        switches: [_switch('start', 10, 'right')],
        diveStart: 10,
      );
      expect(ids, isEmpty);
    });

    test('leaves the window alone when any switch in it names another '
        'cylinder', () {
      final ids = redundantStartingSwitchIds(
        tanks: [
          _tank('back'),
          _tank('stage', order: 1, role: TankRole.stage),
        ],
        switches: [_switch('a', 0, 'stage'), _switch('b', 10, 'back')],
        diveStart: 0,
      );
      expect(ids, isEmpty);
    });

    test('drops every start-window switch when all name the starting '
        'cylinder (two computers)', () {
      final ids = redundantStartingSwitchIds(
        tanks: [_tank('air')],
        switches: [_switch('a', 4, 'air'), _switch('b', 10, 'air')],
        diveStart: 4,
      );
      expect(ids, {'a', 'b'});
    });

    test('on the loop the diluent is the starting cylinder', () {
      final tanks = [
        _tank('bailout', role: TankRole.bailout),
        _tank(
          'dil',
          order: 1,
          role: TankRole.diluent,
          gasMix: const GasMix(o2: 21),
        ),
      ];
      expect(
        redundantStartingSwitchIds(
          tanks: tanks,
          switches: [_switch('s', 10, 'dil')],
          diveStart: 10,
          onLoop: true,
        ),
        {'s'},
      );
      expect(
        redundantStartingSwitchIds(
          tanks: tanks,
          switches: [_switch('s', 10, 'bailout')],
          diveStart: 10,
          onLoop: true,
        ),
        isEmpty,
      );
    });

    test('keeps a starting switch to a suit inflation bottle', () {
      final ids = redundantStartingSwitchIds(
        tanks: [
          _tank('air'),
          _tank('argon', order: 1, role: TankRole.suitInflation),
        ],
        switches: [_switch('s', 10, 'argon')],
        diveStart: 10,
      );
      expect(ids, isEmpty);
    });

    test('nothing without cylinders or switches', () {
      expect(
        redundantStartingSwitchIds(
          tanks: const [],
          switches: [_switch('s', 10, 'air')],
          diveStart: 10,
        ),
        isEmpty,
      );
      expect(
        redundantStartingSwitchIds(
          tanks: [_tank('air')],
          switches: const [],
          diveStart: 10,
        ),
        isEmpty,
      );
    });
  });
}
