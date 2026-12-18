import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_computer/domain/entities/dive_computer_connection.dart';
import 'package:submersion/features/dive_computer/domain/services/dive_cable_known_computer.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';

final _at = DateTime.utc(2026, 12, 1);

DiveComputer _computer(String id, {String? manufacturer}) => DiveComputer(
  id: id,
  name: id,
  manufacturer: manufacturer,
  createdAt: _at,
  updatedAt: _at,
);

DiveComputerConnection _connection(
  String computerId,
  DiveComputerConnectionKind kind, {
  String? address,
}) => DiveComputerConnection(
  id: '$computerId-${kind.name}',
  computerId: computerId,
  kind: kind,
  firstUsedAt: _at,
  lastUsedAt: _at,
  address: address,
);

void main() {
  test('the fallback is the Dive Computers section of Transfer', () {
    expect(diveCableImportFallbackLocation, '/transfer?selected=computers');
  });

  test('no computers: none is known', () {
    expect(
      diveCableKnownComputer(computers: const [], connections: const {}),
      isNull,
    );
  });

  test('the one computer used over USB here is the known one', () {
    final a = _computer('a');
    final known = diveCableKnownComputer(
      computers: [a, _computer('b')],
      connections: {
        'a': [
          _connection(
            'a',
            DiveComputerConnectionKind.usb,
            address: '/dev/bus/usb/001/002',
          ),
        ],
        'b': [
          _connection(
            'b',
            DiveComputerConnectionKind.ble,
            address: 'AA:BB:CC:DD:EE:FF',
          ),
        ],
      },
    );
    expect(known, a);
  });

  test('a USB connection used only on another device does not count', () {
    expect(
      diveCableKnownComputer(
        computers: [_computer('a')],
        connections: {
          'a': [_connection('a', DiveComputerConnectionKind.usb)],
        },
      ),
      isNull,
    );
  });

  test('several USB computers: the diver picks', () {
    expect(
      diveCableKnownComputer(
        computers: [_computer('a'), _computer('b')],
        connections: {
          for (final id in ['a', 'b'])
            id: [
              _connection(id, DiveComputerConnectionKind.usb, address: 'COM3'),
            ],
        },
      ),
      isNull,
    );
  });

  group('a cable with reprogrammed ids', () {
    final mares = _computer('mares', manufacturer: 'Mares');
    final suunto = _computer('suunto', manufacturer: 'Suunto');
    final connections = {
      for (final id in ['mares', 'suunto'])
        id: [_connection(id, DiveComputerConnectionKind.usb, address: 'x')],
    };

    test('skips the only USB computer when it is of another maker', () {
      expect(
        diveCableKnownComputer(
          computers: [mares],
          connections: connections,
          vendorId: 0x0403,
          productId: 0xF680,
        ),
        isNull,
      );
    });

    test('picks the one computer of its maker among several', () {
      expect(
        diveCableKnownComputer(
          computers: [mares, suunto],
          connections: connections,
          vendorId: 0x0403,
          productId: 0xF680,
        ),
        suunto,
      );
    });

    test('a stock bridge chip or an unknown maker filters nothing', () {
      expect(
        diveCableKnownComputer(
          computers: [mares],
          connections: connections,
          vendorId: 0x10C4,
          productId: 0xEA60,
        ),
        mares,
      );
      final unnamed = _computer('mares');
      expect(
        diveCableKnownComputer(
          computers: [unnamed],
          connections: connections,
          vendorId: 0x0403,
          productId: 0xF680,
        ),
        unnamed,
      );
    });

    test('a rebadged model of the cable\'s family counts', () {
      for (final (manufacturer, productId) in [
        ('Dive Rite', 0x0522),
        ('Apeks', 0x0522),
        ('Scubapro', 0x0522),
        ('Tusa', 0x0521),
      ]) {
        final rebadged = _computer('mares', manufacturer: manufacturer);
        expect(
          diveCableKnownComputer(
            computers: [rebadged],
            connections: connections,
            vendorId: 0x04B8,
            productId: productId,
          ),
          rebadged,
          reason: manufacturer,
        );
      }
    });

    test('a maker name is matched however it is spelled', () {
      final aqualung = _computer('mares', manufacturer: 'Aqua Lung');
      expect(diveCableMakers(0x0403, 0xF460), contains('aqualung'));
      expect(
        diveCableKnownComputer(
          computers: [aqualung],
          connections: connections,
          vendorId: 0x0403,
          productId: 0xF460,
        ),
        aqualung,
      );
    });
  });
}
