import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_computer/domain/entities/dive_computer_connection.dart';
import 'package:submersion/features/dive_computer/domain/services/dive_cable_import_location.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';

final _at = DateTime.utc(2026, 12, 1);

DiveComputer _computer(String id) =>
    DiveComputer(id: id, name: id, createdAt: _at, updatedAt: _at);

DiveComputerConnection _connection(
  String computerId,
  DiveComputerConnectionKind kind, {
  String? address,
  DateTime? localLastUsedAt,
  String? id,
}) => DiveComputerConnection(
  id: id ?? '$computerId-${kind.name}',
  computerId: computerId,
  kind: kind,
  firstUsedAt: _at,
  lastUsedAt: _at,
  address: address,
  localLastUsedAt: localLastUsedAt,
);

void main() {
  test('no computers opens the Dive Computers section', () {
    expect(
      diveCableImportLocation(computers: const [], connections: const {}),
      diveCableImportFallbackLocation,
    );
    expect(diveCableImportFallbackLocation, '/transfer?selected=computers');
  });

  test('the one computer used over USB here opens its download', () {
    final location = diveCableImportLocation(
      computers: [_computer('a'), _computer('b')],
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
    expect(location, '/dive-computers/a/download?connection=a-usb');
  });

  test('a USB connection used only on another device does not count', () {
    expect(
      diveCableImportLocation(
        computers: [_computer('a')],
        connections: {
          'a': [_connection('a', DiveComputerConnectionKind.usb)],
        },
      ),
      diveCableImportFallbackLocation,
    );
  });

  test('several USB computers let the diver pick', () {
    expect(
      diveCableImportLocation(
        computers: [_computer('a'), _computer('b')],
        connections: {
          for (final id in ['a', 'b'])
            id: [
              _connection(id, DiveComputerConnectionKind.usb, address: 'COM3'),
            ],
        },
      ),
      diveCableImportFallbackLocation,
    );
  });

  test('a computer with two USB connections picks the latest here', () {
    final location = diveCableImportLocation(
      computers: [_computer('a')],
      connections: {
        'a': [
          _connection(
            'a',
            DiveComputerConnectionKind.usb,
            id: 'old',
            address: 'x',
            localLastUsedAt: DateTime.utc(2026, 1, 1),
          ),
          _connection(
            'a',
            DiveComputerConnectionKind.usb,
            id: 'new id',
            address: 'y',
            localLastUsedAt: DateTime.utc(2026, 6, 1),
          ),
        ],
      },
    );
    // The connection id is query-encoded.
    expect(location, '/dive-computers/a/download?connection=new+id');
    expect(Uri.parse(location).queryParameters['connection'], 'new id');
  });
}
