import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_transmitter_serials.dart';

pigeon.TankInfo _parsed(int index, double? start, int? serial, {int? usage}) =>
    pigeon.TankInfo(
      index: index,
      gasMixIndex: 0,
      startPressureBar: start,
      transmitterSerial: serial,
      usage: usage,
    );

Map<String, dynamic> _meta(double? start) => {'startPressure': start};

void main() {
  group('withTransmitterSerials carries the Avelo Hydrotank (issue #4657)', () {
    // DC_USAGE_HYDROTANK: the fork's tag for the Avelo Hydrotank.
    const hydrotank = 4;

    test('a tank paired in slot order with the tagged tank is the '
        'Hydrotank', () {
      final tanks = withTransmitterSerials(
        [_meta(200.0), _meta(210.0)],
        [_parsed(0, 200.1, 12345, usage: hydrotank), _parsed(1, 210.1, 76287)],
      );

      expect(tanks[0]['role'], TankRole.hydrotank.name);
      expect(tanks[1].containsKey('role'), isFalse);
    });

    test('a tank paired by its start pressure with the tagged tank is the '
        'Hydrotank', () {
      final tanks = withTransmitterSerials(
        [_meta(null), _meta(150.3)],
        [_parsed(0, 150.2, 12345, usage: hydrotank)],
      );

      expect(tanks[0].containsKey('role'), isFalse);
      expect(tanks[1]['role'], TankRole.hydrotank.name);
    });

    test('an unpaired tank takes no role from the tagged tank', () {
      // Two metadata tanks equally close to the one parsed tank: neither
      // pairs, so neither may claim its tag.
      final tanks = withTransmitterSerials(
        [_meta(200.0), _meta(200.4)],
        [_parsed(0, 200.2, 12345, usage: hydrotank)],
      );

      expect(tanks.any((t) => t.containsKey('role')), isFalse);
    });
  });

  group('withTransmitterSerials (issue #4388)', () {
    test('gives each tank the serial of the parsed tank it pairs with', () {
      final tanks = withTransmitterSerials(
        [_meta(206.8), _meta(190.0), _meta(185.2)],
        [
          _parsed(0, 206.9, 12345),
          _parsed(1, 190.1, 76287),
          _parsed(2, 185.0, 76290),
        ],
      );

      expect(tanks.map((t) => t['transmitterSerial']), [
        '12345',
        '76287',
        '76290',
      ]);
    });

    test('pairs by pressure when the lists differ in length', () {
      // A transmitter that was on but never read a pressure is in the
      // metadata only; libdivecomputer drops it.
      final tanks = withTransmitterSerials(
        [_meta(null), _meta(190.0), _meta(150.3)],
        [_parsed(0, 150.2, 76290), _parsed(1, 190.1, 76287)],
      );

      expect(tanks.map((t) => t['transmitterSerial']), [
        null,
        '76287',
        '76290',
      ]);
    });

    test('equal pressures pair in slot order when both lists line up', () {
      final tanks = withTransmitterSerials(
        [_meta(206.8), _meta(206.8)],
        [_parsed(0, 206.9, 76287), _parsed(1, 206.7, 76290)],
      );

      expect(tanks.map((t) => t['transmitterSerial']), ['76287', '76290']);
    });

    test('leaves the serial empty when the pairing is unclear', () {
      final tanks = withTransmitterSerials(
        [_meta(206.8), _meta(206.8), _meta(100)],
        [_parsed(0, 206.9, 76287), _parsed(1, 206.7, 76290)],
      );

      expect(tanks.map((t) => t['transmitterSerial']), [null, null, null]);
    });

    test('never pairs across a pressure gap', () {
      final tanks = withTransmitterSerials(
        [_meta(206.8)],
        [_parsed(0, 180.0, 76287)],
      );

      expect(tanks.single.containsKey('transmitterSerial'), isFalse);
    });

    test('ignores parsed tanks that report no serial', () {
      final tanks = withTransmitterSerials(
        [_meta(206.8)],
        [_parsed(0, 206.8, null)],
      );

      expect(tanks.single.containsKey('transmitterSerial'), isFalse);
    });

    test('keeps every other key and returns new maps', () {
      final meta = {'startPressure': 206.8, 'name': 'T1'};
      final tanks = withTransmitterSerials([meta], [_parsed(0, 206.8, 12345)]);

      expect(tanks.single['name'], 'T1');
      expect(meta.containsKey('transmitterSerial'), isFalse);
    });
  });

  group('readingsOnListedTanks (issue #5931)', () {
    Map<String, dynamic> point(int t, Map<int, double> readings) => {
      'timestamp': t,
      'allTankPressures': [
        for (final r in readings.entries)
          {'pressure': r.value, 'tankIndex': r.key},
      ],
    };

    Map<int, double> readingsOf(Map<String, dynamic> point) => {
      for (final r in point['allTankPressures'] as List<Map<String, dynamic>>)
        r['tankIndex'] as int: r['pressure'] as double,
    };

    test('moves a reading to the listed tank its transmitter pairs with', () {
      // T1 is switched on but never read: libdivecomputer numbers T2 as 0.
      final profile = readingsOnListedTanks(
        [
          point(10, {0: 190.0, 1: 150.0}),
        ],
        [
          {'name': 'T1'},
          {'name': 'T2', 'transmitterSerial': '111'},
          {'name': 'T3', 'transmitterSerial': '222'},
        ],
        [_parsed(0, 190.0, 111), _parsed(1, 150.0, 222)],
      );

      expect(readingsOf(profile.single), {1: 190.0, 2: 150.0});
    });

    test('keeps a sample with no transmitter readings as it is once tanks '
        'moved', () {
      final bare = {'timestamp': 20, 'depth': 12.0};
      final profile = readingsOnListedTanks(
        [
          point(10, {0: 190.0}),
          bare,
        ],
        [
          {'name': 'T1'},
          {'name': 'T2', 'transmitterSerial': '111'},
        ],
        [_parsed(0, 190.0, 111)],
      );

      expect(readingsOf(profile.first), {1: 190.0});
      expect(profile.last, same(bare));
    });

    test('drops a reading no listed tank can take once tanks moved', () {
      final profile = readingsOnListedTanks(
        [
          point(10, {0: 190.0, 1: 150.0}),
        ],
        [
          {'name': 'T1'},
          {'name': 'T2', 'transmitterSerial': '111'},
        ],
        [_parsed(0, 190.0, 111), _parsed(1, 150.0, 333)],
      );

      expect(readingsOf(profile.single), {1: 190.0});
    });

    test('an unpaired transmitter\'s readings go to the listed tank its start '
        'pressure names, not to a free switched-on slot', () {
      // T1 is switched on but never read, T2 has no serial to pair by, and
      // T3 pairs: libdivecomputer numbers T2 as 0 and T3 as 1.
      final profile = readingsOnListedTanks(
        [
          point(10, {0: 150.0, 1: 190.0}),
        ],
        [
          {'name': 'T1'},
          {'name': 'T2', 'startPressure': 150.0},
          {'name': 'T3', 'startPressure': 190.0, 'transmitterSerial': '222'},
        ],
        [_parsed(0, 150.0, null), _parsed(1, 190.0, 222)],
      );

      expect(readingsOf(profile.single), {1: 150.0, 2: 190.0});
    });

    test('drops an unpaired transmitter\'s readings when no open tank\'s '
        'start pressure agrees', () {
      final profile = readingsOnListedTanks(
        [
          point(10, {0: 150.0, 1: 190.0}),
        ],
        [
          {'name': 'T1'},
          {'name': 'T2', 'startPressure': 120.0},
          {'name': 'T3', 'startPressure': 190.0, 'transmitterSerial': '222'},
        ],
        [_parsed(0, 150.0, null), _parsed(1, 190.0, 222)],
      );

      expect(readingsOf(profile.single), {2: 190.0});
    });

    test('drops the readings of transmitters whose start pressures name the '
        'same open tanks', () {
      final profile = readingsOnListedTanks(
        [
          point(10, {0: 150.0, 1: 151.0, 2: 190.0}),
        ],
        [
          {'name': 'T1'},
          {'name': 'T2', 'startPressure': 150.0},
          {'name': 'T3', 'startPressure': 150.0},
          {'name': 'T4', 'startPressure': 190.0, 'transmitterSerial': '222'},
        ],
        [
          _parsed(0, 150.0, null),
          _parsed(1, 151.0, null),
          _parsed(2, 190.0, 222),
        ],
      );

      expect(readingsOf(profile.single), {3: 190.0});
    });

    test('leaves the profile alone when every tank is where it is listed', () {
      final points = [
        point(10, {0: 190.0, 1: 150.0}),
      ];
      final profile = readingsOnListedTanks(
        points,
        [
          {'name': 'D1', 'transmitterSerial': '111'},
          {'name': 'O2', 'transmitterSerial': '222'},
        ],
        [_parsed(0, 190.0, 111), _parsed(1, 150.0, 222)],
      );

      expect(profile, same(points));
    });

    test('leaves the profile alone when no tank carries a serial', () {
      final points = [
        point(10, {0: 190.0}),
      ];
      final profile = readingsOnListedTanks(
        points,
        [
          {'name': 'T1'},
        ],
        [_parsed(0, 190.0, null)],
      );

      expect(profile, same(points));
    });
  });

  group('withReadingsMovedOff (issue #5931)', () {
    bool marked(Map<String, dynamic> tank) => tank[readingsMovedOffKey] == true;

    test('marks the tank whose position another transmitter\'s readings '
        'leave', () {
      // T1 is switched on but never read, so libdivecomputer numbered T2 as
      // 0 and an older import stored T2's readings on T1.
      final tanks = withReadingsMovedOff(
        [
          {'name': 'T1'},
          {'name': 'T2', 'transmitterSerial': '111'},
        ],
        [_parsed(0, 190.0, 111)],
      );

      expect(tanks.map(marked), [true, false]);
    });

    test('leaves unmarked a tank whose readings are dropped as uncertain', () {
      // C has no serial and no start pressure to place its readings by; B's
      // readings leave position 1 for B's own position.
      final tanks = withReadingsMovedOff(
        [
          {'name': 'C'},
          {'name': 'A'},
          {'name': 'B', 'startPressure': 190.0, 'transmitterSerial': '111'},
        ],
        [_parsed(0, 150.0, null), _parsed(1, 190.0, 111)],
      );

      expect(tanks.map(marked), [false, true, false]);
    });

    test('returns the tanks themselves when no reading moves', () {
      final meta = [
        {'name': 'D1', 'transmitterSerial': '111'},
        {'name': 'O2', 'transmitterSerial': '222'},
      ];

      expect(
        withReadingsMovedOff(meta, [
          _parsed(0, 190.0, 111),
          _parsed(1, 150.0, 222),
        ]),
        same(meta),
      );
    });
  });
}
