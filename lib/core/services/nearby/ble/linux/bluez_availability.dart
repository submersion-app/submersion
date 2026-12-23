import 'package:universal_ble/universal_ble.dart';

/// Where a carrier learns whether Bluetooth is on: the answer now, and
/// changes to it.
typedef BleAvailabilitySource = ({
  Future<AvailabilityState> Function() read,
  Stream<AvailabilityState> Function() updates,
});
