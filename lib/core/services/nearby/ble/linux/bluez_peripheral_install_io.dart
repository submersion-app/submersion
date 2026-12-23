import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/nearby/ble/linux/bluez_peripheral_platform.dart';
import 'package:universal_ble/universal_ble.dart';

bool _installed = false;

/// True on Linux, where this app hosts the nearby service itself; false
/// elsewhere, where the plugin does. Installs once per process, for every
/// carrier after it, and opens no bus connection.
bool installBluezPeripheral() {
  if (!HostPlatform.isLinux) return false;
  if (!_installed) {
    _installed = true;
    UniversalBlePeripheral.setInstance(BluezPeripheralPlatform());
  }
  return true;
}

/// Has the next [installBluezPeripheral] install again, for a test that
/// replaces the plugin's instance.
@visibleForTesting
void forgetBluezPeripheral() => _installed = false;
