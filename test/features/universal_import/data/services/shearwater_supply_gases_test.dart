import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_supply_gases.dart';

// libdivecomputer's dc_usage_t.
const _oxygen = 1;
const _diluent = 2;

/// A tank as Shearwater Cloud's export lists it once its transmitter serial
/// is known: every row carries the dive's first gas profile (issue #5933).
Map<String, dynamic> _meta(String name, {String? serial, GasMix? gas}) => {
  'gasMix': gas ?? const GasMix(o2: 10, he: 70),
  'startPressure': 200.0,
  'name': name,
  'transmitterSerial': ?serial,
};

pigeon.TankInfo _tank(int index, int serial, int? usage) => pigeon.TankInfo(
  // Shearwater never links a tank to a gas mix.
  index: index,
  gasMixIndex: -1,
  startPressureBar: 200.0,
  transmitterSerial: serial,
  usage: usage,
);

pigeon.ParsedDive _dive({
  required List<pigeon.TankInfo> tanks,
  List<pigeon.GasMix> gasMixes = const [],
  List<int?> breathed = const [],
}) => pigeon.ParsedDive(
  fingerprint: 'fp',
  dateTimeYear: 2026,
  dateTimeMonth: 3,
  dateTimeDay: 11,
  dateTimeHour: 9,
  dateTimeMinute: 0,
  dateTimeSecond: 0,
  maxDepthMeters: 40.0,
  avgDepthMeters: 20.0,
  durationSeconds: 3600,
  diveMode: 'ccr',
  samples: [
    for (var i = 0; i < breathed.length; i++)
      pigeon.ProfileSample(
        timeSeconds: i * 10,
        depthMeters: 20.0,
        gasMixIndex: breathed[i],
      ),
  ],
  tanks: tanks,
  gasMixes: gasMixes,
  events: const [],
);

GasMix _gasOf(Map<String, dynamic> tank) => tank['gasMix'] as GasMix;

void main() {
  group('withSupplyGases with the raw log (issue #5933)', () {
    // Open-circuit bailout first, then two diluents; the second is breathed.
    final mixes = [
      pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 35.0),
      pigeon.GasMix(
        index: 1,
        o2Percent: 18.0,
        hePercent: 45.0,
        usage: _diluent,
      ),
      pigeon.GasMix(
        index: 2,
        o2Percent: 10.0,
        hePercent: 70.0,
        usage: _diluent,
      ),
    ];

    test('the oxygen transmitter holds oxygen, not the first gas profile', () {
      final tanks = withSupplyGases(
        [_meta('D1', serial: '111'), _meta('O2', serial: '222')],
        parsed: _dive(
          tanks: [_tank(0, 111, _diluent), _tank(1, 222, _oxygen)],
          gasMixes: mixes,
          breathed: [2, 2, 2],
        ),
        onTheLoop: true,
      );

      expect(_gasOf(tanks[1]), const GasMix(o2: 100, he: 0));
      expect(tanks[1]['role'], TankRole.oxygenSupply.name);
      expect(_gasOf(tanks[0]), const GasMix(o2: 10, he: 70));
      expect(tanks[0]['role'], TankRole.diluent.name);
    });

    test('the oxygen cylinder takes a gas mix the raw log tags as oxygen', () {
      final tanks = withSupplyGases(
        [_meta('O2', serial: '222')],
        parsed: _dive(
          tanks: [_tank(0, 222, _oxygen)],
          gasMixes: [
            ...mixes,
            pigeon.GasMix(
              index: 3,
              o2Percent: 99.0,
              hePercent: 0.0,
              usage: _oxygen,
            ),
          ],
        ),
        onTheLoop: true,
      );

      expect(_gasOf(tanks[0]), const GasMix(o2: 99, he: 0));
    });

    test('the diluent cylinder takes the diluent breathed, not the first gas '
        'profile', () {
      final tanks = withSupplyGases(
        [_meta('D1', serial: '111', gas: const GasMix(o2: 21, he: 35))],
        parsed: _dive(
          tanks: [_tank(0, 111, _diluent)],
          gasMixes: mixes,
          breathed: [0, 2, 2, 2],
        ),
        onTheLoop: true,
      );

      expect(_gasOf(tanks[0]), const GasMix(o2: 10, he: 70));
    });

    test('a diluent cylinder keeps its gas when the raw log tags no '
        'diluent', () {
      final tanks = withSupplyGases(
        [_meta('D1', serial: '111', gas: const GasMix(o2: 12, he: 60))],
        parsed: _dive(
          tanks: [_tank(0, 111, _diluent)],
          gasMixes: [pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 0.0)],
        ),
        onTheLoop: true,
      );

      expect(_gasOf(tanks[0]), const GasMix(o2: 12, he: 60));
      expect(tanks[0]['role'], TankRole.diluent.name);
    });

    test('an untagged tank of an open-circuit dive stays as it is', () {
      final meta = _meta('T1', serial: '111', gas: const GasMix(o2: 32));
      final tanks = withSupplyGases(
        [meta],
        parsed: _dive(
          tanks: [_tank(0, 111, null)],
          gasMixes: [pigeon.GasMix(index: 0, o2Percent: 32.0, hePercent: 0.0)],
        ),
        onTheLoop: false,
      );

      expect(tanks, [meta]);
    });

    test('off the loop, a usage tag changes nothing', () {
      final meta = _meta('O2', serial: '222');
      final tanks = withSupplyGases(
        [meta],
        parsed: _dive(tanks: [_tank(0, 222, _oxygen)], gasMixes: mixes),
        onTheLoop: false,
      );

      expect(tanks, [meta]);
    });

    test('a tank the raw log never paired falls back to its name', () {
      final tanks = withSupplyGases(
        [_meta('O2')],
        parsed: _dive(tanks: [_tank(0, 111, _diluent)], gasMixes: mixes),
        onTheLoop: true,
      );

      expect(_gasOf(tanks[0]), const GasMix(o2: 100, he: 0));
      expect(tanks[0]['role'], TankRole.oxygenSupply.name);
    });

    test('an unpaired diluent cylinder takes the diluent breathed, not the '
        'first gas profile', () {
      // A raw log from before Shearwater logged serials pairs no tank.
      final tanks = withSupplyGases(
        [_meta('D1', gas: const GasMix(o2: 21, he: 35))],
        parsed: _dive(tanks: const [], gasMixes: mixes, breathed: [0, 2, 2]),
        onTheLoop: true,
      );

      expect(_gasOf(tanks[0]), const GasMix(o2: 10, he: 70));
      expect(tanks[0]['role'], TankRole.diluent.name);
    });

    test('every supply role is marked as read off the transmitter name '
        '(#2595)', () {
      final tanks = withSupplyGases(
        [_meta('D1', serial: '111'), _meta('OC', serial: '222'), _meta('O2')],
        parsed: _dive(
          tanks: [_tank(0, 111, _diluent), _tank(1, 222, _oxygen)],
          gasMixes: mixes,
          breathed: [2, 2],
        ),
        onTheLoop: true,
      );

      for (final tank in tanks) {
        expect(tank['roleSource'], TankRoleSource.transmitterName.name);
      }
    });
  });

  group('withSupplyGases without a raw log', () {
    test('on the loop, an O transmitter holds oxygen and a D transmitter the '
        'diluent', () {
      final tanks = withSupplyGases([
        _meta('D1'),
        _meta('O2'),
      ], onTheLoop: true);

      expect(_gasOf(tanks[0]), const GasMix(o2: 10, he: 70));
      expect(tanks[0]['role'], TankRole.diluent.name);
      expect(_gasOf(tanks[1]), const GasMix(o2: 100, he: 0));
      expect(tanks[1]['role'], TankRole.oxygenSupply.name);
      // Both read off the name alone, so both can still be corrected.
      expect(tanks[0]['roleSource'], TankRoleSource.transmitterName.name);
      expect(tanks[1]['roleSource'], TankRoleSource.transmitterName.name);
    });

    test('off the loop, the name means nothing', () {
      final meta = _meta('O2');
      final tanks = withSupplyGases([meta], onTheLoop: false);

      expect(tanks, [meta]);
    });

    test('a name that starts with neither letter stays as it is', () {
      final meta = _meta('T1');
      final tanks = withSupplyGases([meta], onTheLoop: true);

      expect(tanks, [meta]);
    });
  });
}
