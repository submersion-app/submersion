import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/nearby/ble/linux/bluez_scanner.dart';
import 'package:submersion/core/services/nearby/ble/nearby_gatt.dart';
import 'package:universal_ble/universal_ble.dart';

import '../../../../../support/fake_ble_radio.dart';

/// Answers a start with each of [starts] in turn, then works.
class _Plugin extends FakeAppleCentral {
  _Plugin([this.starts = const []]) : super(serviceUuid: nearbyServiceUuid);

  final List<Future<void> Function()> starts;
  final log = <String>[];

  @override
  Future<AvailabilityState> getBluetoothAvailabilityState() async {
    final attempt = log.where((l) => l == 'start').length;
    log.add('start');
    if (attempt < starts.length) await starts[attempt]();
    return AvailabilityState.poweredOn;
  }

  @override
  Future<void> startScan({
    ScanFilter? scanFilter,
    PlatformConfig? platformConfig,
  }) async => log.add('scan ${scanFilter?.withServices.single}');

  @override
  Future<void> stopScan() async => log.add('stop');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final filter = ScanFilter(withServices: [nearbyServiceUuid]);

  /// What [body] gives when run in a guarded zone, as an availability check
  /// runs it. An error future does not cross into or out of one.
  Future<T> guarded<T>(Future<T> Function() body) {
    final result = Completer<T>();
    runZonedGuarded(
      () async => result.complete(await body()),
      (e, _) => fail('reached the caller\'s zone: $e'),
    );
    return result.future.timeout(const Duration(seconds: 2));
  }

  test('is started once, and scans', () async {
    final plugin = _Plugin();
    useFakeBleRadio(central: plugin);
    final scanner = BluezScanner();

    expect(await Future.wait([scanner.start(), scanner.start()]), [true, true]);
    await scanner.startScan(filter);
    await scanner.stopScan();
    expect(plugin.log, ['start', 'scan $nearbyServiceUuid', 'stop']);
  });

  test('has no scan to stop before it was started', () async {
    final plugin = _Plugin();
    useFakeBleRadio(central: plugin);
    await BluezScanner().stopScan();
    expect(plugin.log, isEmpty);
  });

  test('that failed to start is not asked for anything again: it would never '
      'answer', () async {
    final plugin = FailedLinuxScanner(serviceUuid: nearbyServiceUuid);
    useFakeBleRadio(central: plugin);
    final scanner = BluezScanner();

    for (var check = 0; check < 2; check++) {
      expect(await guarded(scanner.start), isFalse);
      await guarded(() => scanner.startScan(filter));
      await guarded(scanner.stopScan);
    }
    expect(plugin.calls, 1);
  });

  test('that fails without answering has failed', () async {
    // The call that never ends would hold up the plugin's next one.
    addTearDown(UniversalBle.clearQueue);
    final plugin = _Plugin([
      () {
        Completer<void>().completeError(StateError('no adapter'));
        return Completer<void>().future;
      },
    ]);
    useFakeBleRadio(central: plugin);
    final scanner = BluezScanner();
    expect(await guarded(scanner.start), isFalse);
    expect(await guarded(scanner.start), isFalse);
    expect(plugin.log, ['start']);
  });

  test('that took too long to start may be ready the next time', () async {
    final plugin = _Plugin([() async => throw TimeoutException('slow')]);
    useFakeBleRadio(central: plugin);
    final scanner = BluezScanner();
    expect(await guarded(scanner.start), isFalse);
    await scanner.startScan(filter);
    expect(plugin.log, ['start', 'start', 'scan $nearbyServiceUuid']);
  });

  test('that is running survives an error of its own', () async {
    late void Function() failLater;
    final plugin = _Plugin([
      () async {
        final zone = Zone.current;
        failLater = () => zone.handleUncaughtError(
          StateError('bad property'),
          StackTrace.empty,
        );
      },
    ]);
    useFakeBleRadio(central: plugin);
    final scanner = BluezScanner();
    expect(await guarded(scanner.start), isTrue);
    failLater();
    expect(await guarded(scanner.start), isTrue);
  });
}
