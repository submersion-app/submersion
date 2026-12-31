import 'dart:async';
import 'dart:typed_data';

import 'package:universal_ble/universal_ble.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_console_connector.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_session.dart';

final _log = LoggerService.forClass(EncBleConnector);

/// The console's Bluetooth module (Microchip RN487x, "Transparent UART").
const String kEncServiceUuid = '49535343-fe7d-4ae5-8fa9-9fafd205e455';
const String kEncCharacteristicUuid = '49535343-1e4d-4bd9-ba61-23c647249616';

/// Every console advertises as `SEACRAFT-<serial>`.
const String kEncNamePrefix = 'SEACRAFT-';

/// How long [EncBleConnector.prepare] waits for an adapter that reports
/// `unknown` to settle.
const Duration _availabilitySettle = Duration(seconds: 3);

/// What the download page makes of the adapter's [state]. An adapter that
/// is still starting (`unknown`) counts as off, as `BleNearbyCarrier` has
/// it: the page then offers to try again, where "not available on this
/// device" would be wrong on every Apple device.
EncBluetoothState encBluetoothStateOf(AvailabilityState state) =>
    switch (state) {
      AvailabilityState.poweredOn => EncBluetoothState.ready,
      AvailabilityState.poweredOff ||
      AvailabilityState.resetting ||
      AvailabilityState.unknown => EncBluetoothState.off,
      AvailabilityState.unauthorized => EncBluetoothState.unauthorized,
      AvailabilityState.unsupported => EncBluetoothState.unsupported,
    };

/// Starts the radio scanning again for the console scan that is listening
/// now, if any. The radio is one for the whole app, so this is too.
Future<void> Function()? _restartLiveScan;

/// [EncConsoleConnector] over `universal_ble` (design spec
/// 2026-12-09-seacraft-enc-ble-import-design.md, D8). Scans by name only, so
/// the dive computer scan is not involved and never shows the console.
class EncBleConnector implements EncConsoleConnector {
  const EncBleConnector();

  @override
  Future<EncBluetoothState> prepare() async {
    try {
      if (BleCapabilities.requiresRuntimePermission &&
          !await UniversalBle.hasPermissions()) {
        await UniversalBle.requestPermissions();
        if (!await UniversalBle.hasPermissions()) {
          return EncBluetoothState.unauthorized;
        }
      }
      var state = await UniversalBle.getBluetoothAvailabilityState();
      if (state == AvailabilityState.unknown) {
        // CoreBluetooth answers unknown until it has started: wait a moment
        // for its real state rather than report one too early.
        state = await UniversalBle.availabilityStream
            .firstWhere((s) => s != AvailabilityState.unknown)
            .timeout(
              _availabilitySettle,
              onTimeout: () => AvailabilityState.unknown,
            );
      }
      return encBluetoothStateOf(state);
    } on Object catch (e) {
      _log.warning('Bluetooth availability check failed: $e');
      return EncBluetoothState.unsupported;
    }
  }

  @override
  Stream<EncConsoleSighting> scan() {
    final seen = <String>{};
    late final StreamController<EncConsoleSighting> controller;
    StreamSubscription<BleDevice>? subscription;
    Future<void>? starting;
    Future<void> Function()? ours;
    var cancelled = false;

    controller = StreamController<EncConsoleSighting>(
      onListen: () async {
        subscription = UniversalBle.scanStream.listen((device) {
          final name = device.name ?? device.rawName ?? '';
          if (!name.startsWith(kEncNamePrefix)) return;
          if (!seen.add(device.deviceId)) return;
          controller.add(
            EncConsoleSighting(deviceId: device.deviceId, name: name),
          );
        }, onError: controller.addError);
        Future<void> start() async {
          // A scan already being stopped is not started again.
          if (cancelled) return;
          final started = starting = UniversalBle.startScan(
            scanFilter: ScanFilter(withNamePrefix: const [kEncNamePrefix]),
          );
          try {
            await started;
          } on Object catch (e, stackTrace) {
            if (!cancelled) controller.addError(e, stackTrace);
          }
        }

        _restartLiveScan = ours = start;
        await start();
      },
      onCancel: () async {
        cancelled = true;
        await subscription?.cancel();
        // A stop sent while the start is still under way can land before
        // it (Apple and Windows run BLE commands side by side), and a stop
        // sent after this returns could stop the next scan instead. So the
        // cancel waits for the start and then stops, and only then is done.
        try {
          await starting;
        } on Object {
          // Reported to the listener, if any; the stop still runs.
        }
        try {
          await UniversalBle.stopScan();
        } on Object catch (e) {
          _log.info('Stopping the console scan failed: $e');
        }
        // A stop that took so long that a newer scan started meanwhile (the
        // page waits for it only so long) stopped that scan too: start it
        // again. Ours is no longer the live one once another has started.
        final live = _restartLiveScan;
        if (live == ours) {
          _restartLiveScan = null;
        } else if (live != null) {
          await live();
        }
      },
    );
    return controller.stream;
  }

  @override
  Future<EncConsoleConnection> connect(String deviceId) async {
    _EncBleConnection? connection;
    try {
      await UniversalBle.connect(
        deviceId,
        timeout: const Duration(seconds: 20),
      );
      try {
        // Larger notifications cost nothing; the console sends at its own
        // pace either way.
        await UniversalBle.requestMtu(deviceId, 247);
      } on Object catch (e) {
        _log.info('MTU request refused, staying at the default: $e');
      }
      final services = await UniversalBle.discoverServices(deviceId);
      final hasSerial = services.any(
        (s) => s.uuid.toLowerCase() == kEncServiceUuid,
      );
      if (!hasSerial) {
        throw StateError('$deviceId has no serial service');
      }
      connection = _EncBleConnection(deviceId);
      await UniversalBle.subscribeNotifications(
        deviceId,
        kEncServiceUuid,
        kEncCharacteristicUuid,
      );
      return connection;
    } on Object {
      await connection?.close();
      try {
        await UniversalBle.disconnect(deviceId);
      } on Object {
        // Already gone.
      }
      rethrow;
    }
  }
}

class _EncBleConnection implements EncConsoleConnection {
  _EncBleConnection(this.deviceId) {
    _valueSub = UniversalBle.characteristicValueStream(
      deviceId,
      kEncCharacteristicUuid,
    ).listen((value) => _notifications.add(value));
    _connectionSub = UniversalBle.connectionStream(deviceId).listen((up) {
      if (!up) _drop();
    });
  }

  final String deviceId;
  final _notifications = StreamController<List<int>>();
  late final StreamSubscription<Uint8List> _valueSub;
  late final StreamSubscription<bool> _connectionSub;
  bool _closed = false;

  @override
  Stream<List<int>> get notifications => _notifications.stream;

  @override
  bool get isClosed => _closed;

  @override
  Future<void> write(Uint8List bytes) async {
    if (_closed) throw const EncConnectionClosedException();
    await UniversalBle.write(
      deviceId,
      kEncServiceUuid,
      kEncCharacteristicUuid,
      bytes,
    );
  }

  void _drop() {
    if (_closed) return;
    _closed = true;
    _valueSub.cancel();
    _connectionSub.cancel();
    _notifications.close();
  }

  @override
  Future<void> close() async {
    _drop();
    try {
      await UniversalBle.disconnect(deviceId);
    } on Object {
      // Already gone.
    }
  }
}
