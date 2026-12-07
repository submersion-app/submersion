import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config.dart';
import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config_item.dart';
import 'package:submersion/features/dive_computer/data/services/transmitter_registry_matcher.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';

/// Issue #5323: a transmitter that moves between cylinders is set up from
/// the one configuration whose transmitters are exactly the dive's and that
/// fits its mode, or not at all.
final _t0 = DateTime.utc(2026, 12, 1);

Transmitter _key(
  String id,
  String serial,
  String item, {
  TankRole role = TankRole.backGas,
  double? volumeL = 12,
  bool isConfigured = true,
}) => Transmitter(
  id: id,
  transmitterSerial: serial,
  transmitterEquipmentId: item,
  label: 'Fixed $id',
  role: role,
  volumeL: volumeL,
  isConfigured: isConfigured,
  createdAt: _t0,
  updatedAt: _t0,
);

CylinderConfigItem _cyl(
  String id,
  TankRole role, {
  String? label,
  String? transmitter,
  double? volumeL,
  int sortOrder = 0,
}) => CylinderConfigItem(
  id: id,
  configId: 'c',
  sortOrder: sortOrder,
  label: label,
  tankRole: role,
  volumeL: volumeL,
  transmitterEquipmentId: transmitter,
  createdAt: _t0,
  updatedAt: _t0,
);

CylinderConfig _config(
  String id,
  List<CylinderConfigItem> items, {
  String? equipmentId,
}) => CylinderConfig(
  id: id,
  name: id,
  equipmentId: equipmentId,
  items: items,
  createdAt: _t0,
  updatedAt: _t0,
);

TankData _tank(int index, String serial, {String role = 'backGas'}) => TankData(
  index: index,
  o2Percent: 21,
  transmitterSerial: serial,
  role: role,
);

// The GPS Swift ("gps") and the plain Swift ("swift"), as gear items with
// one serial key each.
final _keys = [_key('k1', '111111', 'gps'), _key('k2', '222222', 'swift')];

final _singles = _config('singles', [
  _cyl('s1', TankRole.backGas, label: 'Single', transmitter: 'gps'),
]);
final _doubles = _config('doubles', [
  _cyl('d1', TankRole.twinSet, label: 'Doubles', transmitter: 'gps'),
]);
final _sidemount = _config('sidemount', [
  _cyl('l', TankRole.sidemountLeft, label: 'Left', transmitter: 'gps'),
  _cyl(
    'r',
    TankRole.sidemountRight,
    label: 'Right',
    transmitter: 'swift',
    sortOrder: 1,
  ),
]);
final _ccr = _config('ccr', [
  _cyl('dil', TankRole.diluent, label: 'Dil', transmitter: 'gps', volumeL: 3),
  _cyl(
    'o2',
    TankRole.oxygenSupply,
    label: 'O2',
    transmitter: 'swift',
    volumeL: 3,
    sortOrder: 1,
  ),
  _cyl('bo', TankRole.bailout, label: 'Bailout', sortOrder: 2),
], equipmentId: 'rebreather');

void main() {
  group('with sidemount and CCR on both transmitters', () {
    final matcher = TransmitterMatcher.fromEntries(
      _keys,
      configurations: [_sidemount, _ccr],
    );

    test('an open-circuit dive takes the sidemount cylinders', () {
      final out = applyTransmitterRegistry(
        [_tank(0, '222222'), _tank(1, '111111')],
        matcher,
        computerId: 'pc',
        diveMode: DiveMode.oc,
      );

      expect(out[0].role, TankRole.sidemountRight.name);
      expect(out[0].tankName, 'Right');
      expect(out[1].role, TankRole.sidemountLeft.name);
      expect(out[1].tankName, 'Left');
      // A rented cylinder's configuration has no size, so none is written.
      expect(out[0].volumeLiters, isNull);
    });

    test('a CCR dive takes the rebreather cylinders, with their size', () {
      final out = applyTransmitterRegistry(
        [_tank(0, '111111'), _tank(1, '222222')],
        matcher,
        computerId: 'pc',
        diveMode: DiveMode.ccr,
      );

      expect(out[0].role, TankRole.diluent.name);
      expect(out[0].volumeLiters, 3);
      expect(out[1].role, TankRole.oxygenSupply.name);
      expect(out[1].tankName, 'O2');
    });

    test('the computer\'s own size is kept', () {
      const reported = TankData(
        index: 0,
        o2Percent: 21,
        transmitterSerial: '111111',
        volumeLiters: 2,
      );
      final out = applyTransmitterRegistry(
        [reported, _tank(1, '222222')],
        matcher,
        computerId: 'pc',
        diveMode: DiveMode.ccr,
      );

      expect(out[0].volumeLiters, 2);
    });

    test('the transmitters\' own fixed setups are never applied', () {
      expect(
        matcher.match(serial: '111111', computerId: 'pc', index: 0),
        isNull,
      );
      expect(
        matcher.knows(serial: '111111', computerId: 'pc', index: 0),
        isTrue,
      );
    });
  });

  test('singles and doubles on the same transmitter tie, so nothing is '
      'guessed', () {
    final matcher = TransmitterMatcher.fromEntries(
      _keys,
      configurations: [_singles, _doubles, _sidemount],
    );
    final tank = _tank(0, '111111', role: 'stage');

    final out = applyTransmitterRegistry(
      [tank],
      matcher,
      computerId: 'pc',
      diveMode: DiveMode.oc,
    );

    expect(out.single, same(tank));
  });

  test(
    'one transmitter alone matches the one configuration it is alone in',
    () {
      final matcher = TransmitterMatcher.fromEntries(
        _keys,
        configurations: [_doubles, _sidemount],
      );

      final out = applyTransmitterRegistry(
        [_tank(0, '111111')],
        matcher,
        computerId: 'pc',
        diveMode: DiveMode.oc,
      );

      expect(out.single.role, TankRole.twinSet.name);
      expect(out.single.tankName, 'Doubles');
    },
  );

  test('a dive whose transmitters fit no configuration is left as it came', () {
    final matcher = TransmitterMatcher.fromEntries(
      _keys,
      configurations: [_ccr],
    );
    final tanks = [_tank(0, '111111'), _tank(1, '222222')];

    final out = applyTransmitterRegistry(
      tanks,
      matcher,
      computerId: 'pc',
      diveMode: DiveMode.oc,
    );

    expect(out[0], same(tanks[0]));
    expect(out[1], same(tanks[1]));
  });

  test('a transmitter on no configuration keeps its fixed setup beside a '
      'placed one', () {
    final matcher = TransmitterMatcher.fromEntries(
      [
        ..._keys,
        _key('k3', '333333', 'stage-tx', role: TankRole.stage, volumeL: 7),
      ],
      configurations: [_doubles],
    );

    final out = applyTransmitterRegistry(
      [_tank(0, '111111'), _tank(1, '333333')],
      matcher,
      computerId: 'pc',
      diveMode: DiveMode.oc,
    );

    expect(out[0].role, TankRole.twinSet.name);
    expect(out[1].role, TankRole.stage.name);
    expect(out[1].volumeLiters, 7);
  });

  test('a transmitter the app registered from a download counts once it is '
      'placed on a configuration', () {
    final matcher = TransmitterMatcher.fromEntries(
      [_key('k1', '111111', 'gps', isConfigured: false)],
      configurations: [_doubles],
    );

    final out = applyTransmitterRegistry(
      [_tank(0, '111111')],
      matcher,
      computerId: 'pc',
      diveMode: DiveMode.oc,
    );

    expect(out.single.role, TankRole.twinSet.name);
  });

  test('a placed transmitter known by its channel matches by channel', () {
    final byChannel = Transmitter(
      id: 'k1',
      diveComputerId: 'pc',
      channelIndex: 0,
      transmitterEquipmentId: 'gps',
      label: 'GPS',
      role: TankRole.backGas,
      createdAt: _t0,
      updatedAt: _t0,
    );
    final matcher = TransmitterMatcher.fromEntries(
      [byChannel],
      configurations: [_doubles],
    );

    expect(
      matcher.placed(serial: null, computerId: 'pc', index: 0),
      same(byChannel),
    );
    expect(matcher.match(serial: null, computerId: 'pc', index: 0), isNull);
  });

  test('a configuration with no transmitter takes no part', () {
    final plain = _config('plain', [_cyl('p', TankRole.backGas)]);
    expect(TransmitterConfiguration.of(plain), isNull);
    expect(
      TransmitterMatcher.fromEntries(const [], configurations: [plain]).isEmpty,
      isTrue,
    );
  });

  test(
    'a configuration with a diluent is a rebreather\'s even with no unit',
    () {
      final config = _config('loop', [
        _cyl('d', TankRole.diluent, transmitter: 'gps'),
      ]);
      final view = TransmitterConfiguration.of(config)!;
      expect(view.fits(DiveMode.ccr), isTrue);
      expect(view.fits(DiveMode.scr), isTrue);
      expect(view.fits(DiveMode.oc), isFalse);
    },
  );

  // What a re-parse and a download's notice read (issue #5323): a placed
  // transmitter counts as set up only where a configuration fit its dive.
  group('the registry\'s reach', () {
    test('a tie sets nothing up and leaves the tank unfitted', () {
      final matcher = TransmitterMatcher.fromEntries(
        _keys,
        configurations: [_singles, _doubles],
      );

      final reach = transmitterRegistryReach(
        [_tank(0, '111111')],
        matcher,
        computerId: 'pc',
        diveMode: DiveMode.oc,
      );

      expect(reach.setUp, isEmpty);
      expect(reach.unfitted, {0});
    });

    test('a fitting configuration sets every placed tank up', () {
      final matcher = TransmitterMatcher.fromEntries(
        _keys,
        configurations: [_sidemount, _ccr],
      );

      final reach = transmitterRegistryReach(
        [_tank(0, '111111'), _tank(1, '222222')],
        matcher,
        computerId: 'pc',
        diveMode: DiveMode.oc,
      );

      expect(reach.setUp, {0, 1});
      expect(reach.unfitted, isEmpty);
    });

    test('a fixed entry sets its tank up beside an unfitted placed one', () {
      final matcher = TransmitterMatcher.fromEntries(
        [
          ..._keys,
          _key('k3', '333333', 'stage-tx', role: TankRole.stage, volumeL: 7),
        ],
        configurations: [_ccr],
      );

      final reach = transmitterRegistryReach(
        [_tank(0, '111111'), _tank(1, '333333'), _tank(2, '999999')],
        matcher,
        computerId: 'pc',
        diveMode: DiveMode.oc,
      );

      expect(reach.setUp, {1});
      expect(reach.unfitted, {0});
    });
  });
}
