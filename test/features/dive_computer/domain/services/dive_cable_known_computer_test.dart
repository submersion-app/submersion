import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_computer/domain/entities/dive_computer_connection.dart';
import 'package:submersion/features/dive_computer/domain/services/dive_cable_known_computer.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';

final _at = DateTime.utc(2026, 12, 1);

DiveComputer _computer(String id) =>
    DiveComputer(id: id, name: id, createdAt: _at, updatedAt: _at);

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
}
