import 'dart:async';

import 'package:submersion/core/services/logger_service.dart';
import 'package:universal_ble/universal_ble.dart';

/// The plugin's scanner on Linux, asked for nothing once it has failed to
/// start (issue #3732).
///
/// It connects to BlueZ on first use and does not try again after a failure
/// (universal_ble 3.1.0): every later call waits on the failed start, and a
/// caller in another guarded zone never hears of it. One such call would hold
/// up the nearby link until the app restarts, advertising included. So the
/// start is made here, in a guarded zone of its own, and its outcome kept.
///
/// The plugin has one scanner per process, so an app has one of these.
class BluezScanner {
  static final _log = LoggerService.forClass(BluezScanner);

  /// Whether the scanner started; null until that is known.
  bool? _started;
  Future<bool>? _starting;

  /// Starts the scanner unless that was done before, and says whether it can
  /// be used. A computer where it cannot is still found by other devices.
  Future<bool> start() async =>
      _started ??
      await (_starting ??= _start().whenComplete(() => _starting = null));

  Future<bool> _start() {
    final usable = Completer<bool>();
    void settle(bool value) {
      if (!usable.isCompleted) usable.complete(value);
    }

    // The error may come with an answer, without one, or after the plugin's
    // time limit has given one. Once the scanner runs, what it reports later
    // is not about its start.
    void fail(Object error) {
      _log.warning('The Bluetooth scanner reported an error: $error');
      _started ??= false;
      settle(false);
    }

    runZonedGuarded(() async {
      try {
        await UniversalBle.getBluetoothAvailabilityState();
        _started ??= true;
        settle(_started!);
      } on TimeoutException {
        // Still starting, perhaps: the next caller asks again.
        settle(false);
      } on Object catch (e) {
        fail(e);
      }
    }, (e, _) => fail(e));
    return usable.future;
  }

  /// Does nothing on a computer that cannot scan.
  Future<void> startScan(ScanFilter filter) async {
    if (await start()) await UniversalBle.startScan(scanFilter: filter);
  }

  Future<void> stopScan() async {
    if (_started ?? false) await UniversalBle.stopScan();
  }
}
