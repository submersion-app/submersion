import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_ble/universal_ble.dart';
// ignore: implementation_imports
import 'package:universal_ble/src/universal_ble_pigeon/universal_ble_pigeon_channel.dart';

import 'package:submersion/features/seacraft_enc/data/enc_ble_connector.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_console_connector.dart';

/// A radio that logs its scan starts and stops and can hold a start open,
/// as a platform reply can take a moment.
class _ScanRadio extends UniversalBlePlatform {
  final log = <String>[];

  /// Holds the next start until completed.
  Completer<void>? holdNextStart;

  @override
  Future<void> startScan({
    ScanFilter? scanFilter,
    PlatformConfig? platformConfig,
  }) async {
    log.add('start');
    final hold = holdNextStart;
    holdNextStart = null;
    await hold?.future;
    log.add('started');
  }

  /// Holds the next stop until completed.
  Completer<void>? holdNextStop;

  @override
  Future<void> stopScan() async {
    final hold = holdNextStop;
    holdNextStop = null;
    await hold?.future;
    log.add('stop');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('scan', () {
    late _ScanRadio radio;

    setUp(() {
      radio = _ScanRadio();
      UniversalBle.setInstance(radio);
      // Apple and Windows run BLE commands side by side; the test host
      // would otherwise queue them as Android does.
      UniversalBle.queueType = QueueType.none;
    });

    tearDown(() {
      UniversalBle.queueType = QueueType.auto;
      UniversalBle.setInstance(UniversalBlePigeonChannel.instance);
    });

    test(
      'a scan cancelled while starting stops before the next one starts',
      () async {
        const connector = EncBleConnector();
        final hold = radio.holdNextStart = Completer<void>();
        final first = connector.scan().listen((_) {});
        await Future<void>.delayed(Duration.zero);

        // The platform answers the first start only after the cancel began.
        unawaited(
          Future<void>.delayed(const Duration(milliseconds: 10), hold.complete),
        );
        await first.cancel();
        final second = connector.scan().listen((_) {});
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(radio.log, ['start', 'started', 'stop', 'start', 'started']);
        await second.cancel();
      },
    );

    test('a stop that lands after the next scan started restarts it', () async {
      const connector = EncBleConnector();
      final first = connector.scan().listen((_) {});
      await Future<void>.delayed(Duration.zero);

      // The platform answers the first stop only after the next scan began,
      // as when the page gave up waiting for it.
      final hold = radio.holdNextStop = Completer<void>();
      final firstStopped = first.cancel();
      await Future<void>.delayed(Duration.zero);
      final second = connector.scan().listen((_) {});
      await Future<void>.delayed(Duration.zero);
      hold.complete();
      await firstStopped;
      await Future<void>.delayed(Duration.zero);

      expect(radio.log, [
        'start',
        'started',
        'start',
        'started',
        'stop',
        'start',
        'started',
      ]);
      await second.cancel();
    });
  });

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
