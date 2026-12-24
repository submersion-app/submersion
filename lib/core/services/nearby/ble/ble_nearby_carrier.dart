import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:universal_ble/universal_ble.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/nearby/ble/ble_advertising_pass.dart';
import 'package:submersion/core/services/nearby/ble/ble_chunker.dart';
import 'package:submersion/core/services/nearby/ble/ble_link_ledger.dart';
import 'package:submersion/core/services/nearby/ble/ble_outbox.dart';
import 'package:submersion/core/services/nearby/ble/nearby_gatt.dart';
import 'package:submersion/core/services/nearby/nearby_carrier.dart';

/// The nearby link over Bluetooth LE.
///
/// As a central (every platform) it scans for the Submersion service,
/// connects, writes its bytes to the inbox and reads the peer's bytes from
/// the outbox. As a peripheral (every platform but the web) it hosts the
/// service and turns each central that subscribes or writes into an
/// incoming endpoint.
///
/// Both directions are flow-controlled by the link itself: writes with
/// response one way, reads the other. A one-byte notification on the
/// doorbell only says bytes are waiting; a slow poll covers one the
/// platform dropped.
///
/// Tested on real devices only (see the spec's manual checklist); every
/// layer above it runs against the in-memory carrier in CI.
class BleNearbyCarrier implements NearbyCarrier {
  BleNearbyCarrier({
    this.writeWithoutResponse = false,
    this.peripheralPoll = const Duration(milliseconds: 50),
    this.peripheralPatience = const Duration(seconds: 5),
    this.sharedConnection = false,
    this.hangUpPatience = const Duration(seconds: 5),
    bool? canAdvertise,
    bool? needsPermission,
    Future<AvailabilityState> Function()? readAvailability,
    Stream<AvailabilityState> Function()? availabilityUpdates,
    Future<void> Function(ScanFilter filter)? startScan,
    Future<void> Function()? stopScan,
  }) : _canAdvertise = canAdvertise ?? BleCapabilities.supportsPeripheralApi,
       _needsPermission =
           needsPermission ?? BleCapabilities.requiresRuntimePermission,
       _readAvailability =
           readAvailability ?? UniversalBle.getBluetoothAvailabilityState,
       _availabilityUpdates =
           availabilityUpdates ?? (() => UniversalBle.availabilityStream),
       _startScan =
           startScan ??
           ((filter) => UniversalBle.startScan(scanFilter: filter)),
       _stopScan = stopScan ?? UniversalBle.stopScan;

  final bool _canAdvertise;
  final bool _needsPermission;
  final Future<AvailabilityState> Function() _readAvailability;
  final Stream<AvailabilityState> Function() _availabilityUpdates;
  final Future<void> Function(ScanFilter filter) _startScan;
  final Future<void> Function() _stopScan;

  /// How often, and how long, hosting asks whether the peripheral manager
  /// has reached its first state.
  final Duration peripheralPoll;
  final Duration peripheralPatience;

  /// Central writes without an acknowledgement are faster but can be
  /// dropped when a platform's buffer is full; a lost chunk ends the
  /// session (the frame or the cipher fails) and a full copy resumes.
  final bool writeWithoutResponse;

  /// Links to a device, dialled and incoming, share one Bluetooth
  /// connection, as on Linux: hanging up on one would end the other. So
  /// the connection stays up until the last link over it closes, and the
  /// advertisement is withdrawn while any link is open. A device that saw it
  /// would dial back, not knowing whom it is already linked to, and on
  /// closing the spare link could drop the connection in use.
  final bool sharedConnection;
  final _ledger = BleLinkLedger();

  /// How long a dial waits for the last connection to the same device to
  /// end before it fails. BlueZ takes about two seconds.
  final Duration hangUpPatience;

  static final _log = LoggerService.forClass(BleNearbyCarrier);

  final _sightings = StreamController<NearbyPeerSighting>.broadcast();
  final _incoming = StreamController<NearbyEndpoint>.broadcast();
  final _peripheralEnds = <String, _PeripheralEnd>{};

  /// The MTU each central negotiated, kept from the moment it connects: it
  /// asks for a larger MTU before it subscribes, so before its endpoint
  /// exists.
  final _mtuByCentral = <String, int>{};

  /// Centrals whose session this device ended while they stay connected.
  /// Their trailing writes belong to the finished session and must not
  /// open a new one; a fresh subscription or connection clears the mark.
  final _endedCentrals = <String>{};

  /// Ended centrals whose ignored writes are already in the log, so a
  /// central that keeps writing is named once rather than per write.
  final _ignoringCentrals = <String>{};
  StreamSubscription<BleDevice>? _scanSub;
  final _peripheralSubs = <StreamSubscription<Object?>>[];

  /// Availability as this carrier reports it. Bluetooth itself is followed
  /// only after the first [checkAvailability], which the link makes only
  /// when it wants the radio: touching Bluetooth at launch would show the
  /// permission prompt to every diver, and on Linux without BlueZ raise an
  /// error.
  final _availability = StreamController<NearbyAvailability>.broadcast();
  StreamSubscription<AvailabilityState>? _availabilitySub;

  /// This carrier's request handlers and peripheral listeners are set up.
  bool _peripheralWired = false;

  /// This carrier has hosted the nearby service, and Bluetooth has not gone
  /// off since.
  bool _serviceInPlace = false;

  bool _findable = true;
  final _findableChanges = StreamController<bool>.broadcast();

  @override
  bool get canAdvertise => _canAdvertise;

  @override
  bool get isFindable => _canAdvertise && _findable;

  @override
  Stream<bool> get findableChanges => _findableChanges.stream;

  void _setFindable(bool findable) {
    if (_findable == findable || _findableChanges.isClosed) return;
    _findable = findable;
    _findableChanges.add(findable);
  }

  @override
  Stream<NearbyPeerSighting> get sightings => _sightings.stream;

  @override
  Stream<NearbyEndpoint> get incoming => _incoming.stream;

  @override
  Stream<NearbyAvailability> get availability => _availability.stream;

  static NearbyAvailability _map(AvailabilityState state) => switch (state) {
    AvailabilityState.poweredOn => NearbyAvailability.ready,
    AvailabilityState.unauthorized => NearbyAvailability.unauthorized,
    AvailabilityState.unsupported => NearbyAvailability.unsupported,
    AvailabilityState.poweredOff ||
    AvailabilityState.resetting ||
    AvailabilityState.unknown => NearbyAvailability.bluetoothOff,
  };

  /// Runs in a guarded zone: universal_ble 3.1.0 on Linux without BlueZ
  /// fails an internal completer nobody listens to, an error no caller can
  /// catch otherwise.
  @override
  Future<NearbyAvailability> checkAvailability() {
    final result = Completer<NearbyAvailability>();
    void settle(NearbyAvailability value) {
      if (!result.isCompleted) result.complete(value);
    }

    runZonedGuarded(
      () async {
        try {
          if (_needsPermission && !await UniversalBle.hasPermissions()) {
            await UniversalBle.requestPermissions();
            if (!await UniversalBle.hasPermissions()) {
              settle(NearbyAvailability.unauthorized);
              return;
            }
          }
          final state = _map(await _readAvailability());
          _followAvailability();
          settle(state);
        } on Object catch (e) {
          _log.warning('Bluetooth availability check failed: $e');
          settle(NearbyAvailability.unsupported);
        }
      },
      (Object e, StackTrace _) {
        _log.warning('Bluetooth reported an error: $e');
        settle(NearbyAvailability.unsupported);
      },
    );
    return result.future;
  }

  /// Starts forwarding Bluetooth's own availability changes, once.
  void _followAvailability() {
    if (_availabilitySub != null) return;
    _availabilitySub = _availabilityUpdates().listen((state) {
      if (state != AvailabilityState.poweredOn) _serviceInPlace = false;
      if (!_availability.isClosed) _availability.add(_map(state));
    }, onError: (Object e) => _log.info('Bluetooth availability error: $e'));
  }

  // -------------------------------------------------------------------
  // Central

  @override
  Future<void> startScanning() async {
    await _scanSub?.cancel();
    _scanSub = UniversalBle.scanStream.listen((device) {
      if (_sightings.isClosed || !device.services.contains(nearbyServiceUuid)) {
        return;
      }
      _sightings.add(
        NearbyPeerSighting(
          transportId: device.deviceId,
          seenAt: DateTime.now(),
        ),
      );
    });
    await _startScan(ScanFilter(withServices: [nearbyServiceUuid]));
  }

  @override
  Future<void> stopScanning() async {
    await _scanSub?.cancel();
    _scanSub = null;
    try {
      await _stopScan();
    } on Object catch (e) {
      _log.info('Stopping the nearby scan failed: $e');
    }
  }

  @override
  Future<NearbyEndpoint> connect(String transportId) async {
    // A dial counts as a link from its start: it takes seconds, in which
    // the other device could see this one and dial back.
    _linkOpened(transportId);
    _ledger.releaseHold(transportId);
    if (sharedConnection) {
      await _matchAdvertisingQuietly();
      if (!await _ledger.disconnected(transportId, within: hangUpPatience)) {
        _linkClosed(transportId);
        throw NearbyConnectFailed('$transportId is still disconnecting');
      }
    }
    var open = true;
    void gone() {
      if (!open) return;
      open = false;
      _linkClosed(transportId);
    }

    // Also once the connection was lost: by the time this link is closed the
    // device may be back over a new one, which is not this link's to end.
    var hungUp = false;
    StreamSubscription<bool>? connection;
    Future<void> hangUp() async {
      gone();
      unawaited(connection?.cancel());
      if (sharedConnection && hungUp) return;
      hungUp = true;
      await _hangUp(transportId);
    }

    _CentralEnd? end;
    try {
      await UniversalBle.connect(
        transportId,
        timeout: const Duration(seconds: 15),
      );
      // Not left to the end, which stops listening when a request fails, and
      // that is often the first sign of a lost connection.
      connection = UniversalBle.connectionStream(transportId).listen((up) {
        if (up) return;
        hungUp = true;
        unawaited(connection?.cancel());
        end?._drop();
      });
      final mtu = await UniversalBle.requestMtu(transportId, 517);
      final services = await UniversalBle.discoverServices(transportId);
      if (!services.any((s) => s.uuid == nearbyServiceUuid)) {
        await hangUp();
        throw NearbyConnectFailed('$transportId has no Submersion service');
      }
      end = _CentralEnd(
        transportId,
        mtu: mtu,
        withoutResponse: writeWithoutResponse,
        onDropped: gone,
        hangUp: hangUp,
      );
      await UniversalBle.subscribeNotifications(
        transportId,
        nearbyServiceUuid,
        nearbyDoorbellUuid,
      );
      return end;
    } on NearbyConnectFailed {
      rethrow;
    } on Object catch (e) {
      // Its poll and listeners would otherwise outlive the failed connect.
      end?._drop();
      await hangUp();
      throw NearbyConnectFailed('$e');
    }
  }

  /// Ends the connection a dialled link used, unless another link to the
  /// same device still needs it. Unsubscribing then keeps a later dial over
  /// the same connection recognisable as a new session.
  Future<void> _hangUp(String transportId) async {
    try {
      if (sharedConnection && _ledger.hasLink(transportId)) {
        _ledger.holdDisconnect(transportId);
        await UniversalBle.unsubscribe(
          transportId,
          nearbyServiceUuid,
          nearbyDoorbellUuid,
        );
      } else {
        await _ledger.disconnecting(
          transportId,
          UniversalBle.disconnect(transportId),
        );
      }
    } on Object {
      // Already gone.
    }
  }

  // -------------------------------------------------------------------
  // Links sharing a connection. None of this runs without
  // [sharedConnection].

  void _linkOpened(String deviceId) {
    if (!sharedConnection) return;
    _ledger.opened(deviceId);
    unawaited(_matchAdvertisingQuietly());
  }

  void _linkClosed(String deviceId) {
    if (!sharedConnection) return;
    _ledger.closed(deviceId);
    if (_ledger.takeHeldDisconnect(deviceId)) unawaited(_hangUp(deviceId));
    unawaited(_matchAdvertisingQuietly());
  }

  /// The link layer wants this device to be found.
  bool _advertisingWanted = false;
  late final _advertisingPass = BleAdvertisingPass(
    isDue: () => _advertisingWanted && _ledger.isEmpty,
    advertise: _advertise,
    withdraw: _withdrawAdvertising,
  );

  /// For a link opening or closing: the next refresh asks again, and
  /// [isFindable] already says what a failure means.
  Future<void> _matchAdvertisingQuietly() async {
    try {
      await _advertisingPass.run();
    } on Object catch (e) {
      _log.info('Nearby advertising did not come back: $e');
    }
  }

  // -------------------------------------------------------------------
  // Peripheral

  @override
  Future<void> startAdvertising() async {
    if (!canAdvertise) {
      throw UnsupportedError('This platform cannot host the nearby service');
    }
    _advertisingWanted = true;
    await (sharedConnection ? _advertisingPass.run() : _advertise());
  }

  Future<void> _advertise() async {
    try {
      await _hostAndAdvertise();
      _setFindable(true);
    } on NearbyNotFindable {
      _setFindable(false);
      rethrow;
    }
  }

  Future<void> _hostAndAdvertise() async {
    await _hostService();
    // Disposed meanwhile: the next carrier owns the request handlers now.
    if (_incoming.isClosed) return;
    if (!_peripheralWired) {
      UniversalBlePeripheral.setWriteRequestHandlers((
        deviceId,
        characteristicId,
        offset,
        value,
      ) {
        if (characteristicId.toLowerCase() != nearbyInboxUuid ||
            value == null) {
          return null;
        }
        if (_endedCentrals.contains(deviceId)) {
          if (_ignoringCentrals.add(deviceId)) {
            _log.info(
              'Nearby writes from central $deviceId ignored until it '
              'subscribes again: its last session ended here',
            );
          }
          return null;
        }
        _peripheralEnd(deviceId).feed(value);
        return null;
      });
      UniversalBlePeripheral.setReadRequestHandlers((
        deviceId,
        characteristicId,
        offset,
        value,
      ) {
        final end = characteristicId.toLowerCase() == nearbyOutboxUuid
            ? _peripheralEnds[deviceId]
            : null;
        if (end == null) {
          return PeripheralReadRequestResult(value: Uint8List(0));
        }
        return PeripheralReadRequestResult(
          value: end.answerRead(offset),
          offset: offset,
        );
      });
      _peripheralSubs.addAll([
        UniversalBlePeripheral.characteristicSubscriptionStream.listen((e) {
          if (e.characteristicId.toLowerCase() != nearbyDoorbellUuid) return;
          if (e.isSubscribed) {
            _forgetEnded(e.deviceId);
            _peripheralEnd(e.deviceId);
          } else {
            _peripheralEnds.remove(e.deviceId)?.drop();
          }
        }),
        UniversalBlePeripheral.connectionStateStream.listen((e) {
          if (e.connected) {
            _forgetEnded(e.deviceId);
            return;
          }
          _ledger.releaseHold(e.deviceId);
          _peripheralEnds.remove(e.deviceId)?.drop();
          _forgetEnded(e.deviceId);
          _mtuByCentral.remove(e.deviceId);
          // Some adapters cannot advertise while a device is connected, and
          // it often still is when its link closes.
          if (sharedConnection) unawaited(_matchAdvertisingQuietly());
        }),
        UniversalBlePeripheral.mtuChangedStream.listen((e) {
          _mtuByCentral[e.deviceId] = e.mtu;
          _peripheralEnds[e.deviceId]?.readLength = _readLengthFor(e.mtu);
        }),
        // Starting only asks: whether advertising began is reported here.
        UniversalBlePeripheral.advertisingStateStream.listen((e) {
          if (e.error != null) _log.info('Nearby advertising: ${e.error}');
        }),
      ]);
      _peripheralWired = true;
    }
    await UniversalBlePeripheral.startAdvertising(
      services: [nearbyServiceUuid],
    );
  }

  @override
  Future<void> stopAdvertising() async {
    _advertisingWanted = false;
    await (sharedConnection
        ? _matchAdvertisingQuietly()
        : _withdrawAdvertising());
  }

  Future<void> _withdrawAdvertising() async {
    if (!canAdvertise || !_peripheralWired) return;
    try {
      await UniversalBlePeripheral.stopAdvertising();
    } on Object catch (e) {
      _log.info('Stopping nearby advertising failed: $e');
    }
  }

  Future<void> _hostService() async {
    if (_serviceInPlace) return;
    await _awaitPeripheralManager();
    // Set first: Bluetooth going off during an await below clears it.
    _serviceInPlace = true;
    try {
      // Never added to what is there. The GATT server outlives a carrier, so
      // adding alone could give centrals two of the service, and the plugin's
      // list cannot say what is hosted: it names a service from the moment
      // it is asked to add it, and keeps it when Apple empties its GATT
      // database as Bluetooth goes off.
      await UniversalBlePeripheral.clearServices();
      await UniversalBlePeripheral.addService(_nearbyService());
    } on Object {
      _serviceInPlace = false;
      rethrow;
    }
  }

  static BlePeripheralService _nearbyService() => BlePeripheralService(
    uuid: nearbyServiceUuid,
    characteristics: [
      BlePeripheralCharacteristic(
        uuid: nearbyInboxUuid,
        properties: const [
          CharacteristicProperty.write,
          CharacteristicProperty.writeWithoutResponse,
        ],
        permissions: const [PeripheralAttributePermission.writeable],
      ),
      BlePeripheralCharacteristic(
        uuid: nearbyOutboxUuid,
        properties: const [CharacteristicProperty.read],
        permissions: const [PeripheralAttributePermission.readable],
      ),
      BlePeripheralCharacteristic(
        uuid: nearbyDoorbellUuid,
        properties: const [CharacteristicProperty.notify],
        permissions: const [PeripheralAttributePermission.readable],
      ),
    ],
  );

  /// Waits for the peripheral manager's first state. The plugin creates the
  /// manager on first use, and Apple silently drops every command sent
  /// before it reports power-on: the service would never be hosted, though
  /// the plugin would go on listing it. Only [PeripheralReadinessState.unknown]
  /// is waited out: on Android the advertise permission reads as
  /// unauthorized until advertising asks for it.
  Future<void> _awaitPeripheralManager() async {
    final watch = Stopwatch()..start();
    while (await UniversalBlePeripheral.getAvailabilityState() ==
        PeripheralReadinessState.unknown) {
      if (watch.elapsed >= peripheralPatience) {
        throw StateError('The Bluetooth peripheral manager did not start');
      }
      await Future<void>.delayed(peripheralPoll);
    }
  }

  /// Stops listening to Bluetooth. The service stays hosted until the next
  /// carrier replaces it and takes the request handlers over.
  Future<void> dispose() async {
    _advertisingPass.stop();
    await _scanSub?.cancel();
    _scanSub = null;
    for (final sub in _peripheralSubs) {
      await sub.cancel();
    }
    _peripheralSubs.clear();
    await _availabilitySub?.cancel();
    _availabilitySub = null;
    for (final end in _peripheralEnds.values.toList()) {
      end.drop();
    }
    await _sightings.close();
    await _incoming.close();
    await _availability.close();
    await _findableChanges.close();
  }

  /// The largest read answer that cannot trigger a long read: an ATT read
  /// response holds MTU - 1 bytes, and one that fills it invites the
  /// central to ask for more.
  static int _readLengthFor(int mtu) => (mtu - 4).clamp(19, 508);

  void _forgetEnded(String deviceId) {
    _endedCentrals.remove(deviceId);
    _ignoringCentrals.remove(deviceId);
  }

  /// The endpoint for a central, created on its first subscription or
  /// write, whichever arrives first.
  _PeripheralEnd _peripheralEnd(String deviceId) {
    final existing = _peripheralEnds[deviceId];
    if (existing != null) return existing;
    // Named in the log: when a device says it reached this one and no
    // session follows, this line says whether the link arrived at all.
    _log.info('Nearby link from central $deviceId opened');
    final end = _PeripheralEnd(
      deviceId,
      onClosed: () {
        if (_peripheralEnds[deviceId] != null) _endedCentrals.add(deviceId);
        _peripheralEnds.remove(deviceId);
        _linkClosed(deviceId);
      },
    );
    _linkOpened(deviceId);
    final mtu = _mtuByCentral[deviceId];
    if (mtu != null) end.readLength = _readLengthFor(mtu);
    _peripheralEnds[deviceId] = end;
    // Apple reports no MTU event to a peripheral; the notify limit is the
    // MTU less its 3-byte header, so a read answer one byte under it is safe.
    unawaited(
      UniversalBlePeripheral.getMaximumNotifyLength(deviceId).then((limit) {
        if (limit != null) end.readLength = (limit - 1).clamp(19, 508);
      }, onError: (Object _) {}),
    );
    if (!_incoming.isClosed) _incoming.add(end);
    return end;
  }
}

/// This device as the central: writes to the peer's inbox, reads its
/// outbox whenever the doorbell rings or the poll comes round.
class _CentralEnd implements NearbyEndpoint {
  _CentralEnd(
    this.transportId, {
    required this.mtu,
    required this.withoutResponse,
    required void Function() onDropped,
    required Future<void> Function() hangUp,
  }) : _onDropped = onDropped,
       _hangUp = hangUp {
    _doorbellSub = UniversalBle.characteristicValueStream(
      transportId,
      nearbyDoorbellUuid,
    ).listen((_) => _pump());
    _poll = Timer.periodic(const Duration(milliseconds: 250), (_) => _pump());
  }

  @override
  final String transportId;
  final int mtu;
  final bool withoutResponse;

  /// The link ended, whichever side ended it; may run more than once.
  final void Function() _onDropped;

  /// Lets go of the Bluetooth connection. Never throws.
  final Future<void> Function() _hangUp;
  final _inbound = StreamController<Uint8List>();
  late final StreamSubscription<Uint8List> _doorbellSub;
  late final Timer _poll;
  bool _closed = false;
  bool _pumping = false;
  bool _again = false;

  @override
  bool get isInitiator => true;

  @override
  Stream<Uint8List> get inbound => _inbound.stream;

  /// Reads the outbox until the peer has nothing waiting. A doorbell that
  /// rings mid-pump runs one more round instead of a second pump.
  Future<void> _pump() async {
    if (_closed) return;
    if (_pumping) {
      _again = true;
      return;
    }
    _pumping = true;
    try {
      do {
        _again = false;
        while (!_closed) {
          final chunk = await UniversalBle.read(
            transportId,
            nearbyServiceUuid,
            nearbyOutboxUuid,
          );
          if (chunk.isEmpty) break;
          _inbound.add(chunk);
        }
      } while (_again && !_closed);
    } on Object {
      _drop();
    } finally {
      _pumping = false;
    }
  }

  @override
  Future<void> send(Uint8List bytes) async {
    if (_closed) throw const NearbyLinkClosed();
    try {
      for (final chunk in BleChunker.split(bytes, mtu)) {
        await UniversalBle.write(
          transportId,
          nearbyServiceUuid,
          nearbyInboxUuid,
          chunk,
          withoutResponse: withoutResponse,
        );
      }
    } on Object {
      _drop();
      throw const NearbyLinkClosed();
    }
  }

  void _drop() {
    if (_closed) return;
    _closed = true;
    _poll.cancel();
    _doorbellSub.cancel();
    _inbound.close();
    _onDropped();
  }

  @override
  Future<void> close() async {
    _drop();
    await _hangUp();
  }
}

/// A central connected to this device: its inbox writes are the inbound
/// stream, and what this device sends waits in an outbox for its reads.
class _PeripheralEnd implements NearbyEndpoint {
  _PeripheralEnd(this.transportId, {required void Function() onClosed})
    : _onClosed = onClosed;

  @override
  final String transportId;
  final void Function() _onClosed;
  final _inbound = StreamController<Uint8List>();
  final _outbox = BleOutbox();
  int readLength = 19;
  bool _closed = false;

  /// [close] is waiting for the outbox to drain: nothing more is queued,
  /// or a send loop still running (the next base part) would refill it.
  bool _closing = false;

  static final _appleSlices =
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  @override
  bool get isInitiator => false;

  @override
  Stream<Uint8List> get inbound => _inbound.stream;

  void feed(Uint8List value) {
    if (!_closed) _inbound.add(Uint8List.fromList(value));
  }

  Uint8List answerRead(int offset) => _outbox.read(
    offset: offset,
    maxLength: readLength,
    platformSlices: _appleSlices,
  );

  @override
  Future<void> send(Uint8List bytes) async {
    if (_closed || _closing) throw const NearbyLinkClosed();
    final ring = _outbox.isEmpty;
    final queued = _outbox.enqueue(bytes);
    if (ring) unawaited(_ringDoorbell());
    await queued;
  }

  /// Tells the central bytes are waiting. Best effort: a doorbell the
  /// platform drops is covered by the central's poll.
  Future<void> _ringDoorbell() async {
    try {
      await UniversalBlePeripheral.updateCharacteristicValue(
        characteristicId: nearbyDoorbellUuid,
        value: Uint8List.fromList(const [1]),
        deviceId: transportId,
      );
    } on Object {
      // Queue full or the central is gone; the poll carries on.
    }
  }

  void drop() {
    if (_closed) return;
    _closed = true;
    _outbox.close();
    _inbound.close();
    _onClosed();
  }

  /// A peripheral cannot hang up on a central; it stops listening, and the
  /// central's own close (after its `bye`) ends the connection. What is
  /// still queued (a refusal, a `bye`) is the central's only sign the
  /// session is over, so it gets [drainTimeout] to read it first.
  @override
  Future<void> close() async {
    if (_closed || _closing) return;
    _closing = true;
    await _outbox.drained.timeout(drainTimeout, onTimeout: () {});
    drop();
  }

  static const drainTimeout = Duration(seconds: 3);
}
