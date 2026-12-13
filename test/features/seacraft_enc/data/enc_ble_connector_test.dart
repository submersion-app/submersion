import 'package:flutter_test/flutter_test.dart';
import 'package:universal_ble/universal_ble.dart';

import 'package:submersion/features/seacraft_enc/data/enc_ble_connector.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_console_connector.dart';

void main() {
  group('encBluetoothStateOf', () {
    test('a powered-on adapter is ready', () {
      expect(
        encBluetoothStateOf(AvailabilityState.poweredOn),
        EncBluetoothState.ready,
      );
    });

    test('an adapter still starting up reads as off, not missing', () {
      // CoreBluetooth answers unknown until it has started; calling that
      // "not available on this device" would be wrong on every Apple device.
      expect(
        encBluetoothStateOf(AvailabilityState.unknown),
        EncBluetoothState.off,
      );
      expect(
        encBluetoothStateOf(AvailabilityState.resetting),
        EncBluetoothState.off,
      );
      expect(
        encBluetoothStateOf(AvailabilityState.poweredOff),
        EncBluetoothState.off,
      );
    });

    test('refused and missing Bluetooth keep their own states', () {
      expect(
        encBluetoothStateOf(AvailabilityState.unauthorized),
        EncBluetoothState.unauthorized,
      );
      expect(
        encBluetoothStateOf(AvailabilityState.unsupported),
        EncBluetoothState.unsupported,
      );
    });
  });
}
