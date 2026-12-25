import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/nearby/ble/linux/bluez_peripheral_install_io.dart';
import 'package:universal_ble/universal_ble.dart';

void main() {
  test(
    'Linux gets an advertising half; other platforms keep the plugin\'s',
    () async {
      // A test file before this one may have installed it, and another put
      // its own instance in place since.
      forgetBluezPeripheral();
      addTearDown(() {
        forgetBluezPeripheral();
        if (Platform.isLinux) {
          UniversalBlePeripheral.setInstance(
            UniversalBlePeripheralUnsupported(),
          );
        }
      });

      expect(installBluezPeripheral() != null, Platform.isLinux);
      // A provider restart builds a second carrier.
      expect(installBluezPeripheral() != null, Platform.isLinux);
      if (Platform.isLinux) {
        final can = await UniversalBlePeripheral.getCapabilities();
        expect(can.supportsPeripheralMode, isTrue);
      }
    },
  );
}
