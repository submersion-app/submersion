import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/nearby/ble/linux/bluez_peripheral_platform.dart';
import 'package:submersion/core/services/nearby/ble/linux/bluez_scanner.dart';
import 'package:submersion/core/services/nearby/ble/linux/linux_bluetooth.dart';
import 'package:universal_ble/universal_ble.dart';

LinuxBluetooth? _installed;

/// Has this app host the nearby service itself on Linux, and returns what
/// else a carrier leaves to it there; null elsewhere, where the plugin does
/// it all.
/// Installs once per process, for every carrier after it, and opens no bus
/// connection.
LinuxBluetooth? installBluezPeripheral() {
  if (!HostPlatform.isLinux) return null;
  if (_installed case final installed?) return installed;
  final platform = BluezPeripheralPlatform();
  UniversalBlePeripheral.setInstance(platform);
  return _installed = linuxBluetooth(platform);
}

/// Whether Bluetooth is on is asked of the daemon rather than the plugin,
/// which watches the adapter it found first: once the daemon restarts or the
/// adapter is replaced it says nothing more, and the link would never
/// advertise again.
@visibleForTesting
LinuxBluetooth linuxBluetooth(BluezPeripheralPlatform platform) {
  final scanner = BluezScanner();
  return (
    readAvailability: () async {
      final state = await platform.availability();
      // Where it does not start, other devices can still find this one.
      if (state == AvailabilityState.poweredOn) await scanner.start();
      return state;
    },
    availabilityUpdates: () => platform.availabilityChanges,
    startScan: scanner.startScan,
    // No scan outlives the daemon, but the plugin may not have heard, and its
    // call would start the daemon again.
    stopScan: () async {
      if (!platform.isDaemonStopped) await scanner.stopScan();
    },
  );
}

/// Has the next [installBluezPeripheral] install again, for a test that
/// replaces the plugin's instance.
@visibleForTesting
void forgetBluezPeripheral() => _installed = null;
