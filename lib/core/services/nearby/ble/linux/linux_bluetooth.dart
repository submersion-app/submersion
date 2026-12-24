import 'package:universal_ble/universal_ble.dart';

/// What a carrier leaves to this app's own BlueZ client on Linux, where it
/// would otherwise ask the plugin.
typedef LinuxBluetooth = ({
  Future<AvailabilityState> Function() readAvailability,
  Stream<AvailabilityState> Function() availabilityUpdates,
  Future<void> Function(ScanFilter filter) startScan,
  Future<void> Function() stopScan,
});
