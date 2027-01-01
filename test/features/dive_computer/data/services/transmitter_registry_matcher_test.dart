import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_computer/data/services/transmitter_registry_matcher.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';

Transmitter _entry({
  String id = 'e1',
  String? serial = '180777',
  String? computerId,
  int? channel,
  TankRole role = TankRole.oxygenSupply,
  double? volumeL = 2.0,
  double? workingPressureBar = 232,
  TankMaterial? material = TankMaterial.steel,
  String? presetName,
  String? equipmentId = 'g1',
  String label = 'O2',
  DateTime? updatedAt,
  bool isConfigured = true,
  bool onRentalCylinders = false,
}) => Transmitter(
  id: id,
  transmitterSerial: serial,
  diveComputerId: computerId,
  channelIndex: channel,
  label: label,
  role: role,
  volumeL: volumeL,
  workingPressureBar: workingPressureBar,
  material: material,
  presetName: presetName,
  equipmentId: equipmentId,
  isConfigured: isConfigured,
  onRentalCylinders: onRentalCylinders,
  createdAt: DateTime.utc(2026, 9, 1),
  updatedAt: updatedAt ?? DateTime.utc(2026, 9, 1),
);

void main() {
  test('an entry typed with the leading zero its label prints matches the '
      'number the computer reports (#3367)', () {
    final matcher = TransmitterMatcher.fromEntries([_entry(serial: '076287')]);

    final hit = matcher.match(serial: '76287', computerId: null, index: 0);

    expect(hit?.id, 'e1');
  });

  test('an unconfigured entry does not stamp its label or role (#3676)', () {
    final matcher = TransmitterMatcher.fromEntries([
      _entry(label: 'Transmitter 180777', isConfigured: false),
    ]);
    const tank = TankData(
      index: 0,
      o2Percent: 21,
      transmitterSerial: '180777',
      role: 'stage',
    );

    final out = applyTransmitterRegistry(
      [tank],
      matcher,
      computerId: 'c1',
      diveMode: DiveMode.oc,
    );

    expect(out.single.role, 'stage');
    expect(out.single.tankName, isNull);
    expect(out.single.equipmentId, isNull);
    expect(matcher.match(serial: '180777', computerId: 'c1', index: 0), isNull);
  });

  test('the computer\'s Avelo Hydrotank keeps its role over the registry\'s, '
      'and still takes the entry\'s gear and size (#4657)', () {
    final matcher = TransmitterMatcher.fromEntries([
      _entry(role: TankRole.backGas, label: 'Avelo', volumeL: 10.0),
    ]);
    const tank = TankData(
      index: 0,
      o2Percent: 21,
      transmitterSerial: '180777',
      role: 'hydrotank',
    );

    final out = applyTransmitterRegistry(
      [tank],
      matcher,
      computerId: 'c1',
      diveMode: DiveMode.oc,
    );

    expect(out.single.role, TankRole.hydrotank.name);
    expect(out.single.tankName, isNull);
    expect(out.single.equipmentId, 'g1');
    expect(out.single.volumeLiters, 10.0);
  });

  // Issue #5838. An older app version on another device can still write a
  // cylinder link to an entry whose switch this device set: the switch wins.
  test('a transmitter on rental cylinders applies its role and size and '
      'links no gear cylinder, even with a stale link', () {
    final matcher = TransmitterMatcher.fromEntries([
      _entry(onRentalCylinders: true, equipmentId: 'g1'),
    ]);
    const tank = TankData(
      index: 0,
      o2Percent: 32,
      startPressure: 200,
      endPressure: 60,
      transmitterSerial: '180777',
      role: 'backGas',
    );

    final out = applyTransmitterRegistry(
      [tank],
      matcher,
      computerId: 'c1',
      diveMode: DiveMode.oc,
    );

    expect(out.single.equipmentId, isNull);
    expect(out.single.role, 'oxygenSupply');
    expect(out.single.volumeLiters, 2.0);
  });

  test('a serial match applies role and gear and fills empty specs, but '
      'leaves the name: the label names the transmitter', () {
    final matcher = TransmitterMatcher.fromEntries([_entry()]);
    const tank = TankData(
      index: 0,
      o2Percent: 100,
      startPressure: 200,
      endPressure: 170,
      transmitterSerial: '180777',
      role: 'backGas',
    );

    final out = applyTransmitterRegistry(
      [tank],
      matcher,
      computerId: 'c1',
      diveMode: DiveMode.oc,
    );

    expect(out.single.role, 'oxygenSupply');
    expect(out.single.equipmentId, 'g1');
    expect(out.single.tankName, isNull);
    expect(out.single.volumeLiters, 2.0);
    expect(out.single.workingPressure, 232);
    expect(out.single.material, 'steel');
    expect(out.single.startPressure, 200, reason: 'pressures untouched');
    expect(out.single.o2Percent, 100, reason: 'gas untouched');
  });

  test('a registry match replaces a role read off the transmitter name and '
      'drops that source (#2595)', () {
    // A bailout named "OC" arrives tagged as the oxygen supply.
    final matcher = TransmitterMatcher.fromEntries([
      _entry(role: TankRole.bailout, label: 'OC'),
    ]);
    const tank = TankData(
      index: 0,
      o2Percent: 100,
      transmitterSerial: '180777',
      role: 'oxygenSupply',
      roleSource: 'transmitterName',
    );

    final out = applyTransmitterRegistry(
      [tank],
      matcher,
      computerId: 'c1',
      diveMode: DiveMode.oc,
    );

    expect(out.single.role, 'bailout');
    expect(out.single.roleSource, isNull);
  });

  test('an unmatched tank keeps its role source (#2595)', () {
    final matcher = TransmitterMatcher.fromEntries([_entry()]);
    const tank = TankData(
      index: 0,
      o2Percent: 100,
      transmitterSerial: '999999',
      role: 'oxygenSupply',
      roleSource: 'transmitterName',
    );

    final out = applyTransmitterRegistry(
      [tank],
      matcher,
      computerId: 'c1',
      diveMode: DiveMode.oc,
    );

    expect(out.single.roleSource, 'transmitterName');
  });

  test('a serial padded with whitespace still matches', () {
    final matcher = TransmitterMatcher.fromEntries([_entry()]);
    const tank = TankData(
      index: 0,
      o2Percent: 21,
      transmitterSerial: ' 180777 ',
    );

    final out = applyTransmitterRegistry(
      [tank],
      matcher,
      computerId: null,
      diveMode: DiveMode.oc,
    );

    expect(out.single.role, 'oxygenSupply');
  });

  test('a computer-reported volume is kept over the entry', () {
    final matcher = TransmitterMatcher.fromEntries([_entry()]);
    const tank = TankData(
      index: 0,
      o2Percent: 21,
      volumeLiters: 12,
      transmitterSerial: '180777',
    );

    final out = applyTransmitterRegistry(
      [tank],
      matcher,
      computerId: null,
      diveMode: DiveMode.oc,
    );

    expect(out.single.volumeLiters, 12);
    expect(out.single.role, 'oxygenSupply');
  });

  test('the (computer, channel) fallback matches only that computer', () {
    final matcher = TransmitterMatcher.fromEntries([
      _entry(
        serial: null,
        computerId: 'c1',
        channel: 1,
        role: TankRole.diluent,
      ),
    ]);
    const tank = TankData(index: 1, o2Percent: 21);

    expect(
      applyTransmitterRegistry(
        [tank],
        matcher,
        computerId: 'c1',
        diveMode: DiveMode.oc,
      ).single.role,
      'diluent',
    );
    expect(
      applyTransmitterRegistry(
        [tank],
        matcher,
        computerId: 'c2',
        diveMode: DiveMode.oc,
      ).single.role,
      isNull,
    );
  });

  test('the serial wins over a conflicting channel entry', () {
    final matcher = TransmitterMatcher.fromEntries([
      _entry(id: 'a', serial: '180777', role: TankRole.oxygenSupply),
      _entry(
        id: 'b',
        serial: null,
        computerId: 'c1',
        channel: 0,
        role: TankRole.deco,
      ),
    ]);
    const tank = TankData(index: 0, o2Percent: 21, transmitterSerial: '180777');

    final out = applyTransmitterRegistry(
      [tank],
      matcher,
      computerId: 'c1',
      diveMode: DiveMode.oc,
    );

    expect(out.single.role, 'oxygenSupply');
  });

  test('two tanks on one serial (Teric twins) both get the entry', () {
    final matcher = TransmitterMatcher.fromEntries([_entry()]);
    const tanks = [
      TankData(index: 0, o2Percent: 31, transmitterSerial: '180777'),
      TankData(index: 1, o2Percent: 32, transmitterSerial: '180777'),
    ];

    final out = applyTransmitterRegistry(
      tanks,
      matcher,
      computerId: null,
      diveMode: DiveMode.oc,
    );

    expect(out.map((t) => t.role), ['oxygenSupply', 'oxygenSupply']);
  });

  test('an unmatched tank is returned unchanged', () {
    final matcher = TransmitterMatcher.fromEntries([_entry()]);
    const tank = TankData(index: 0, o2Percent: 21, transmitterSerial: '999');

    final out = applyTransmitterRegistry(
      [tank],
      matcher,
      computerId: null,
      diveMode: DiveMode.oc,
    );

    expect(out.single, same(tank));
  });

  test('the most recently updated duplicate wins', () {
    final matcher = TransmitterMatcher.fromEntries([
      _entry(
        id: 'old',
        role: TankRole.deco,
        updatedAt: DateTime.utc(2026, 1, 1),
      ),
      _entry(
        id: 'new',
        role: TankRole.stage,
        updatedAt: DateTime.utc(2026, 2, 1),
      ),
    ]);

    expect(
      matcher.match(serial: '180777', computerId: null, index: 0)!.id,
      'new',
    );
  });

  test('an entry with a cylinder beats a newer one with only a role, as the '
      'gear link picks it (#3367)', () {
    final entries = [
      _entry(id: 'setUp', serial: '076287', updatedAt: DateTime.utc(2026)),
      _entry(
        id: 'saved',
        serial: '76287',
        role: TankRole.stage,
        volumeL: null,
        equipmentId: null,
        updatedAt: DateTime.utc(2026, 6),
      ),
    ];

    for (final order in [entries, entries.reversed.toList()]) {
      expect(
        TransmitterMatcher.fromEntries(
          order,
        ).match(serial: '76287', computerId: null, index: 0)!.id,
        Transmitter.forSerial(order, '76287')!.id,
      );
    }
    expect(Transmitter.forSerial(entries, '76287')!.id, 'setUp');
  });

  test('equal timestamps break the tie on id, whatever the input order', () {
    final same = DateTime.utc(2026, 3, 1);
    final a = _entry(id: 'a', role: TankRole.deco, updatedAt: same);
    final b = _entry(id: 'b', role: TankRole.stage, updatedAt: same);

    expect(
      TransmitterMatcher.fromEntries([
        a,
        b,
      ]).match(serial: '180777', computerId: null, index: 0)!.id,
      'b',
    );
    expect(
      TransmitterMatcher.fromEntries([
        b,
        a,
      ]).match(serial: '180777', computerId: null, index: 0)!.id,
      'b',
    );
  });

  test('an empty matcher is a no-op', () {
    const tank = TankData(index: 0, o2Percent: 21, transmitterSerial: '180777');
    final out = applyTransmitterRegistry(
      [tank],
      const TransmitterMatcher.empty(),
      computerId: null,
      diveMode: DiveMode.oc,
    );
    expect(out.single, same(tank));
  });
}
