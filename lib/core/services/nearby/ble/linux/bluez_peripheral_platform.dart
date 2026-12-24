import 'dart:async';
import 'dart:typed_data';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/nearby/ble/linux/bluez_daemon.dart';
import 'package:submersion/core/services/nearby/ble/linux/bluez_gatt_objects.dart';
import 'package:submersion/core/services/nearby/nearby_carrier.dart';
import 'package:universal_ble/universal_ble.dart';
// The type addService hands a platform backend; the plugin exports the
// backend interface but not this.
// ignore: implementation_imports
import 'package:universal_ble/src/universal_ble.g.dart' show PeripheralService;

/// The advertising half of universal_ble on Linux, which the plugin does
/// not have (issue #3732): one GATT service and one advertisement, hosted by
/// BlueZ.
///
/// The bus is opened by the first call that needs the daemon. What the
/// daemon holds is forgotten here as soon as it is lost, so the next
/// [startAdvertising], which the link asks for on every refresh, puts it
/// back.
class BluezPeripheralPlatform extends UniversalBlePeripheralPlatform
    implements BluezGattHandler {
  BluezPeripheralPlatform({BluezDaemon? daemon})
    : _daemon = daemon ?? BluezDaemon() {
    _events = _daemon.events.listen(_onEvent);
  }

  static final _log = LoggerService.forClass(BluezPeripheralPlatform);

  final BluezDaemon _daemon;
  late final StreamSubscription<BluezEvent> _events;

  OnPeripheralReadRequest? _onRead;
  OnPeripheralWriteRequest? _onWrite;

  /// The service to host, whether or not the daemon has it now.
  PeripheralService? _service;

  /// What the daemon holds. Each is set before the daemon is asked, so a
  /// loss reported while it answers is not overwritten.
  ({BluezAdapter adapter, BluezGattApplication app})? _hosted;
  ({BluezAdapter adapter, BluezAdvertisementObject ad})? _advertised;

  /// The advertisement is being sent. Off with Bluetooth, which leaves its
  /// registration behind.
  bool _onAir = false;

  /// Devices connected as far as this app was told, and their MTUs.
  final _connected = <String>{};
  final _mtus = <String, int>{};

  /// Registrations run one after another: the plugin gives up waiting for a
  /// command that is still running and starts the next.
  Future<void> _turn = Future.value();

  Future<void> _inTurn(Future<void> Function() step) {
    final result = _turn.then((_) => step());
    _turn = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  // -------------------------------------------------------------------
  // Whether Bluetooth is there

  final _availability = StreamController<AvailabilityState>.broadcast();

  /// Changes to [availability] that the daemon announced. Not what a failed
  /// call shows: a listener that asks again on every change would then ask
  /// for ever.
  Stream<AvailabilityState> get availabilityChanges => _availability.stream;

  Future<AvailabilityState> availability() async =>
      switch (await getAvailabilityState()) {
        PeripheralReadinessState.ready => AvailabilityState.poweredOn,
        PeripheralReadinessState.bluetoothOff => AvailabilityState.poweredOff,
        _ => AvailabilityState.unsupported,
      };

  /// The daemon was stopped, and any ordinary call would start it again.
  bool get isDaemonStopped => _daemon.isStopped;

  void _reportAvailability(AvailabilityState state) {
    if (!_availability.isClosed) _availability.add(state);
  }

  @override
  Future<PeripheralReadinessState> getAvailabilityState() async {
    try {
      final adapter = await _daemon.adapter();
      if (adapter == null) return PeripheralReadinessState.unsupported;
      return adapter.powered
          ? PeripheralReadinessState.ready
          : PeripheralReadinessState.bluetoothOff;
    } on Object catch (e) {
      _log.info('BlueZ did not say whether Bluetooth is on: $e');
      return PeripheralReadinessState.unsupported;
    }
  }

  @override
  Future<void> addService(PeripheralService service, {Duration? timeout}) =>
      _inTurn(() async {
        await _withdrawService();
        _service = service;
        await _host(await _usableAdapter(), service);
      });

  @override
  Future<void> removeService(String serviceId) async {
    if (_service?.uuid == serviceId) await clearServices();
  }

  @override
  Future<void> clearServices() => _inTurn(() async {
    _service = null;
    await _withdrawService();
  });

  @override
  Future<List<String>> getServices() async => [?_service?.uuid];

  @override
  Future<void> startAdvertising({
    required List<String> services,
    String? localName,
    Duration? timeout,
    ManufacturerData? manufacturerData,
    PeripheralPlatformConfig? platformConfig,
  }) => _inTurn(() async {
    if (_onAir) return;
    final service = _service;
    if (service == null) throw StateError('No service to advertise');
    final adapter = await _usableAdapter();
    if (_hosted == null) await _host(adapter, service);
    // A registration from before Bluetooth went off: asking for it again
    // would be answered as already there, and send nothing.
    await _withdrawAdvertisement();
    final ad = BluezAdvertisementObject(serviceUuids: services);
    _advertised = (adapter: adapter, ad: ad);
    _onAir = true;
    try {
      await _daemon.registerAdvertisement(adapter, ad);
    } on Object catch (e) {
      _advertised = null;
      _onAir = false;
      throw await _explained(e, 'advertise the nearby service');
    }
  });

  @override
  Future<void> stopAdvertising() => _inTurn(_withdrawAdvertisement);

  @override
  Future<PeripheralAdvertisingState> getAdvertisingState() async => _onAir
      ? PeripheralAdvertisingState.advertising
      : PeripheralAdvertisingState.idle;

  Future<void> _host(BluezAdapter adapter, PeripheralService service) async {
    final app = BluezGattApplication(service, this);
    _hosted = (adapter: adapter, app: app);
    try {
      await _daemon.registerApplication(adapter, app);
    } on Object catch (e) {
      _hosted = null;
      throw await _explained(e, 'host the nearby service');
    }
  }

  Future<void> _withdrawService() async {
    final hosted = _hosted;
    _hosted = null;
    if (hosted == null) return;
    await _daemon.unregisterApplication(hosted.adapter, hosted.app);
  }

  Future<void> _withdrawAdvertisement() async {
    final advertised = _advertised;
    _advertised = null;
    _onAir = false;
    if (advertised == null) return;
    await _daemon.unregisterAdvertisement(advertised.adapter, advertised.ad);
  }

  /// The adapter, when it can be asked for something now. Bluetooth being
  /// off comes first: it says nothing about what the adapter could do.
  Future<BluezAdapter> _usableAdapter() async {
    final adapter = await _daemon.adapter();
    if (adapter == null) throw StateError('No Bluetooth adapter');
    if (!adapter.powered) throw StateError('Bluetooth is off');
    if (!adapter.canHost) {
      throw const NearbyNotFindable('The Bluetooth adapter has no GATT server');
    }
    if (!adapter.canAdvertise) {
      throw const NearbyNotFindable('The Bluetooth adapter cannot advertise');
    }
    return adapter;
  }

  /// A refusal means this computer cannot be found, unless Bluetooth went
  /// off as the daemon was asked.
  Future<Object> _explained(Object error, String task) async {
    if (error is! BluezRefused) return error;
    _log.warning('BlueZ would not $task: $error');
    return await getAvailabilityState() == PeripheralReadinessState.ready
        ? NearbyNotFindable('$error')
        : StateError('Bluetooth went off: $error');
  }

  // -------------------------------------------------------------------
  // Devices

  @override
  void setReadRequestHandler(OnPeripheralReadRequest? handler) =>
      _onRead = handler;

  @override
  void setWriteRequestHandler(OnPeripheralWriteRequest? handler) =>
      _onWrite = handler;

  @override
  Uint8List? onRead(String characteristicUuid, BluezRequest request) {
    _noteRequest(request);
    final result = _onRead?.call(
      request.deviceId,
      characteristicUuid,
      request.offset,
      null,
    );
    return (result?.status ?? 0) == 0 ? result?.value : null;
  }

  @override
  bool onWrite(
    String characteristicUuid,
    Uint8List value,
    BluezRequest request,
  ) {
    _noteRequest(request);
    final handler = _onWrite;
    if (handler == null) return false;
    // No result is acceptance, as in the plugin's own backends.
    final result = handler(
      request.deviceId,
      characteristicUuid,
      request.offset,
      value,
    );
    return (result?.status ?? 0) == 0;
  }

  /// A device began a new session, but BlueZ does not say which. The carrier
  /// ignores a device whose session it ended until it hears of it again. Only
  /// a device connected alone is sure to be the one; with others there, a
  /// late write of an ended session could open a link, so none is reported,
  /// and a device counts as new once it has disconnected and come back.
  @override
  void onStartNotify(String characteristicUuid) {
    if (_connected.length != 1) return;
    updateConnectionState(
      BlePeripheralConnectionStateChanged(_connected.single, true),
    );
  }

  void _noteRequest(BluezRequest request) {
    _connected.add(request.deviceId);
    final mtu = request.mtu;
    if (mtu == null || _mtus[request.deviceId] == mtu) return;
    _mtus[request.deviceId] = mtu;
    updateMtu(BlePeripheralMtuChanged(request.deviceId, mtu));
  }

  void _onEvent(BluezEvent event) {
    switch (event) {
      case BluezPowerChanged(:final powered):
        if (!powered) _onAir = false;
        _reportAvailability(
          powered ? AvailabilityState.poweredOn : AvailabilityState.poweredOff,
        );
      case BluezDeviceConnection(:final deviceId, :final connected):
        _onConnection(deviceId, connected);
      case BluezDeviceForgotten(:final deviceId):
        if (_connected.contains(deviceId)) _onConnection(deviceId, false);
      case BluezReturned():
        unawaited(availability().then(_reportAvailability));
      case BluezLost(:final byFailedCall):
        _hosted = null;
        _advertised = null;
        _onAir = false;
        for (final deviceId in _connected.toList()) {
          _onConnection(deviceId, false);
        }
        if (!byFailedCall) _reportAvailability(AvailabilityState.unsupported);
    }
  }

  void _onConnection(String deviceId, bool connected) {
    if (connected) {
      _connected.add(deviceId);
    } else {
      _connected.remove(deviceId);
      _mtus.remove(deviceId);
    }
    updateConnectionState(
      BlePeripheralConnectionStateChanged(deviceId, connected),
    );
  }

  @override
  Future<void> updateCharacteristicValue({
    required String characteristicId,
    required Uint8List value,
    String? deviceId,
  }) async {
    final characteristic = _hosted?.app.characteristic(characteristicId);
    if (characteristic == null) {
      throw StateError('$characteristicId is not hosted');
    }
    await characteristic.notify(value);
  }

  /// A notification carries the MTU less its 3-byte header.
  @override
  Future<int?> getMaximumNotifyLength(String deviceId) async {
    final mtu = _mtus[deviceId.toLowerCase()];
    return mtu == null ? null : mtu - 3;
  }

  /// BlueZ does not say who subscribed.
  @override
  Future<List<String>> getSubscribedClients(String characteristicId) async =>
      const [];

  // -------------------------------------------------------------------

  @override
  Future<BlePeripheralCapabilities> getCapabilities() async =>
      const BlePeripheralCapabilities(
        supportsPeripheralMode: true,
        supportsManufacturerDataInAdvertisement: false,
        supportsManufacturerDataInScanResponse: false,
        supportsServiceDataInAdvertisement: false,
        supportsServiceDataInScanResponse: false,
        supportsTargetedCharacteristicUpdate: false,
        supportsAdvertisingTimeout: false,
      );

  /// The nearby service has no descriptors of its own.
  @override
  void setDescriptorReadRequestHandler(
    OnPeripheralDescriptorReadRequest? handler,
  ) {}

  @override
  void setDescriptorWriteRequestHandler(
    OnPeripheralDescriptorWriteRequest? handler,
  ) {}

  @override
  void dispose() {
    unawaited(_events.cancel());
    unawaited(_daemon.close());
    unawaited(_availability.close());
    super.dispose();
  }
}
