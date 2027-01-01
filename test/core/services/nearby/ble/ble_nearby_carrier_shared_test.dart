import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/nearby/ble/ble_nearby_carrier.dart';
import 'package:submersion/core/services/nearby/ble/nearby_gatt.dart';
import 'package:submersion/core/services/nearby/nearby_carrier.dart';
import 'package:submersion/core/services/nearby/nearby_frame.dart';
import 'package:submersion/core/services/nearby/nearby_hello.dart';
import 'package:universal_ble/universal_ble.dart';

import '../../../../support/fake_ble_radio.dart';

/// Two links over one Bluetooth connection, as on Linux (issue #3732).
class _Central extends FakeAppleCentral {
  _Central(this.log) : super(serviceUuid: nearbyServiceUuid);

  final List<String> log;

  /// The next subscription fails, as a dial that gets halfway does.
  bool failSubscribe = false;

  /// Writes fail, as they do from the moment a connection is lost.
  bool failWrites = false;

  /// The device does not host the Submersion service.
  bool hostsNothing = false;

  /// Holds disconnects back until completed: BlueZ takes two seconds over
  /// one, and calls the device connected until it is through.
  Completer<void>? holdDisconnects;
  final _connected = <String>{};

  @override
  Future<BleConnectionState> getConnectionState(String deviceId) async =>
      _connected.contains(deviceId)
      ? BleConnectionState.connected
      : BleConnectionState.disconnected;

  @override
  Future<int> requestMtu(String deviceId, int expectedMtu) async =>
      _connected.contains(deviceId)
      ? await super.requestMtu(deviceId, expectedMtu)
      : throw StateError('$deviceId is not connected');

  @override
  Future<List<BleService>> discoverServices(
    String deviceId,
    bool withDescriptors, {
    DiscoverServicesPlatformConfig? platformConfig,
  }) async => hostsNothing
      ? const []
      : await super.discoverServices(deviceId, withDescriptors);

  @override
  Future<void> connect(
    String deviceId, {
    Duration? connectionTimeout,
    bool autoConnect = false,
    ConnectionPlatformConfig? platformConfig,
  }) {
    log.add('connect $deviceId');
    _connected.add(deviceId);
    return super.connect(deviceId);
  }

  @override
  Future<void> disconnect(String deviceId) async {
    log.add('disconnect $deviceId');
    await holdDisconnects?.future;
    _connected.remove(deviceId);
    await super.disconnect(deviceId);
  }

  @override
  Future<void> setNotifiable(
    String deviceId,
    String service,
    String characteristic,
    BleInputProperty bleInputProperty,
  ) async {
    final off = bleInputProperty == BleInputProperty.disabled;
    log.add('${off ? 'unsubscribe' : 'subscribe'} $deviceId');
    if (!off && failSubscribe) throw StateError('subscription failed');
  }

  @override
  Future<void> writeValue(
    String deviceId,
    String service,
    String characteristic,
    Uint8List value,
    BleOutputProperty bleOutputProperty,
  ) async {
    if (failWrites) throw StateError('$deviceId is not connected');
  }
}

class _Peripheral extends FakeApplePeripheralManager {
  _Peripheral(this.log) {
    powerOn();
  }

  final List<String> log;
  OnPeripheralWriteRequest? _onWrite;
  OnPeripheralReadRequest? _onRead;

  void write(String deviceId, List<int> value) =>
      _onWrite!(deviceId, nearbyInboxUuid, 0, Uint8List.fromList(value));

  List<int> read(String deviceId) =>
      _onRead!(deviceId, nearbyOutboxUuid, 0, null)!.value;

  @override
  void setReadRequestHandler(OnPeripheralReadRequest? handler) =>
      _onRead = handler;

  @override
  void setWriteRequestHandler(OnPeripheralWriteRequest? handler) =>
      _onWrite = handler;

  @override
  Future<void> startAdvertising({
    required List<String> services,
    String? localName,
    Duration? timeout,
    ManufacturerData? manufacturerData,
    PeripheralPlatformConfig? platformConfig,
  }) {
    log.add('advertise');
    return super.startAdvertising(services: services);
  }

  @override
  Future<void> stopAdvertising() {
    log.add('withdraw');
    return super.stopAdvertising();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const peer = 'aa:aa:aa:aa:aa:aa';
  const other = 'bb:bb:bb:bb:bb:bb';

  late List<String> log;
  late _Central central;
  late _Peripheral peripheral;
  late BleNearbyCarrier carrier;
  late List<NearbyEndpoint> incoming;

  void build({
    bool sharedConnection = true,
    Duration hangUpPatience = const Duration(seconds: 5),
  }) {
    log = [];
    central = _Central(log);
    peripheral = _Peripheral(log);
    useFakeBleRadio(central: central, peripheral: peripheral);
    carrier = BleNearbyCarrier(
      canAdvertise: true,
      needsPermission: false,
      sharedConnection: sharedConnection,
      hangUpPatience: hangUpPatience,
    );
    addTearDown(carrier.dispose);
    incoming = [];
    final sub = carrier.incoming.listen(incoming.add);
    addTearDown(sub.cancel);
  }

  setUp(build);

  /// [id] dials this device.
  Future<NearbyEndpoint> linkedInBy(String id) async {
    peripheral.write(id, const [0]);
    await pumpEventQueue();
    return incoming.last;
  }

  /// Bytes [end] delivers from now on.
  List<int> receivedBy(NearbyEndpoint end) {
    final received = <int>[];
    final sub = end.inbound.listen(received.addAll);
    addTearDown(sub.cancel);
    return received;
  }

  Iterable<String> of(String action) => log.where((l) => l.startsWith(action));

  group('the disconnect', () {
    setUp(() => carrier.startAdvertising());

    test('is held back while the same device is linked in, and made once '
        'that link closes', () async {
      final dialled = await carrier.connect(peer);
      final linked = await linkedInBy(peer);
      final received = receivedBy(linked);

      await dialled.close();
      expect(of('disconnect'), isEmpty);
      expect(of('unsubscribe'), ['unsubscribe $peer']);
      peripheral.write(peer, const [7]);
      await pumpEventQueue();
      expect(received, [0, 7]);

      await linked.close();
      await pumpEventQueue();
      expect(of('disconnect'), ['disconnect $peer']);
    });

    test('is made at once by the only link', () async {
      final dialled = await carrier.connect(peer);
      await dialled.close();
      expect(of('disconnect'), ['disconnect $peer']);
      expect(of('unsubscribe'), isEmpty);
    });

    test('is made once when the device turns out not to have the '
        'service', () async {
      central.hostsNothing = true;
      await expectLater(
        carrier.connect(peer),
        throwsA(isA<NearbyConnectFailed>()),
      );
      expect(of('disconnect'), ['disconnect $peer']);
      await pumpEventQueue();
      expect(peripheral.advertising, isTrue);
    });

    test('is not held back by a link to another device', () async {
      final dialled = await carrier.connect(peer);
      await linkedInBy(other);
      await dialled.close();
      expect(of('disconnect'), ['disconnect $peer']);
    });

    test('is held back when a dial fails while the same device is linked '
        'in', () async {
      final linked = await linkedInBy(peer);
      final received = receivedBy(linked);
      central.failSubscribe = true;

      await expectLater(
        carrier.connect(peer),
        throwsA(isA<NearbyConnectFailed>()),
      );
      expect(of('disconnect'), isEmpty);
      peripheral.write(peer, const [7]);
      await pumpEventQueue();
      expect(received, [0, 7]);
    });

    test('is not made twice when a second dial used the held '
        'connection', () async {
      final first = await carrier.connect(peer);
      final linked = await linkedInBy(peer);
      await first.close();

      final second = await carrier.connect(peer);
      expect(of('subscribe'), ['subscribe $peer', 'subscribe $peer']);

      await linked.close();
      await pumpEventQueue();
      expect(of('disconnect'), isEmpty, reason: 'the second dial is open');
      await second.close();
      await pumpEventQueue();
      expect(of('disconnect'), ['disconnect $peer']);
    });

    test('still under way is waited for by a dial to the same device, and '
        'by no other', () async {
      final first = await carrier.connect(peer);
      final linked = await linkedInBy(peer);
      await first.close();
      // The last link closes: nobody waits for the disconnect this starts.
      final held = central.holdDisconnects = Completer<void>();
      addTearDown(() => held.isCompleted ? null : held.complete());
      await linked.close();
      await pumpEventQueue();
      expect(of('disconnect'), ['disconnect $peer']);
      log.clear();

      final again = carrier.connect(peer.toUpperCase());
      unawaited(again.then((_) {}, onError: (Object _) {}));
      await carrier.connect(other);
      expect(of('connect'), ['connect $other']);

      held.complete();
      final second = await again;
      expect(of('connect'), [
        'connect $other',
        'connect ${peer.toUpperCase()}',
      ]);
      await expectLater(second.send(Uint8List(1)), completes);
    });

    test('is not made when the connection dropped by itself', () async {
      final dialled = await carrier.connect(peer);
      await linkedInBy(peer);
      await dialled.close();
      peripheral.updateConnectionState(
        BlePeripheralConnectionStateChanged(peer, false),
      );
      await pumpEventQueue();
      expect(of('disconnect'), isEmpty);
    });
  });

  group('a dialled link whose connection was lost leaves the next '
      'connection to that device alone', () {
    setUp(() => carrier.startAdvertising());

    test('when it hears of the loss first', () async {
      final dialled = await carrier.connect(peer);
      central.updateConnection(peer, false);
      await expectLater(dialled.inbound, emitsDone);

      // The device is back, but has not written yet: no link shows it.
      await dialled.close();
      expect(of('disconnect'), isEmpty);
    });

    test('when a request fails first', () async {
      final dialled = await carrier.connect(peer);
      central.failWrites = true;
      await expectLater(
        dialled.send(Uint8List(1)),
        throwsA(isA<NearbyLinkClosed>()),
      );
      central.updateConnection(peer, false);
      await pumpEventQueue();

      await dialled.close();
      expect(of('disconnect'), isEmpty);
    });

    test('and hangs up on a connection that is still there', () async {
      final dialled = await carrier.connect(peer);
      central.failWrites = true;
      await expectLater(
        dialled.send(Uint8List(1)),
        throwsA(isA<NearbyLinkClosed>()),
      );
      await dialled.close();
      expect(of('disconnect'), ['disconnect $peer']);
    });
  });

  group('the advertisement', () {
    setUp(() async {
      await carrier.startAdvertising();
      expect(peripheral.advertising, isTrue);
      log.clear();
    });

    test('is withdrawn before a dial reaches the radio, and returns when '
        'the link closes', () async {
      final dialled = await carrier.connect(peer);
      expect(log.take(2), ['withdraw', 'connect $peer']);
      expect(peripheral.advertising, isFalse);

      await dialled.close();
      await pumpEventQueue();
      expect(peripheral.advertising, isTrue);
    });

    test('returns when a dial fails', () async {
      central.failSubscribe = true;
      await expectLater(
        carrier.connect(peer),
        throwsA(isA<NearbyConnectFailed>()),
      );
      await pumpEventQueue();
      expect(peripheral.advertising, isTrue);
    });

    test('is withdrawn while a device is linked in, and returns when it '
        'walks away', () async {
      await linkedInBy(peer);
      expect(peripheral.advertising, isFalse);

      peripheral.updateConnectionState(
        BlePeripheralConnectionStateChanged(peer, false),
      );
      await pumpEventQueue();
      expect(peripheral.advertising, isTrue);
    });

    test('returns only after the last of several links', () async {
      final dialled = await carrier.connect(peer);
      final linked = await linkedInBy(other);
      await dialled.close();
      await pumpEventQueue();
      expect(peripheral.advertising, isFalse);

      await linked.close();
      await pumpEventQueue();
      expect(peripheral.advertising, isTrue);
    });

    test('asked for while linked waits for the last link to close', () async {
      final dialled = await carrier.connect(peer);
      log.clear();
      await carrier.startAdvertising();
      expect(of('advertise'), isEmpty);

      await dialled.close();
      await pumpEventQueue();
      expect(of('advertise'), hasLength(1));
    });

    test('stopped while linked does not return', () async {
      final dialled = await carrier.connect(peer);
      await carrier.stopAdvertising();
      await dialled.close();
      await pumpEventQueue();
      expect(peripheral.advertising, isFalse);
      expect(of('advertise'), isEmpty);
    });

    test('that fails to return says this computer cannot be found', () async {
      final dialled = await carrier.connect(peer);
      peripheral.failStart = const NearbyNotFindable('refused');
      await dialled.close();
      await pumpEventQueue();
      expect(carrier.isFindable, isFalse);
    });

    test('refused while the device was still connected returns once that '
        'device disconnects', () async {
      final linked = await linkedInBy(peer);
      peripheral.failStart = const NearbyNotFindable('refused');
      await linked.close();
      await pumpEventQueue();
      expect(carrier.isFindable, isFalse);

      peripheral
        ..failStart = null
        ..updateConnectionState(
          BlePeripheralConnectionStateChanged(peer, false),
        );
      await pumpEventQueue();
      expect(peripheral.advertising, isTrue);
      expect(carrier.isFindable, isTrue);
    });

    test('does not return with a disconnect while another device is '
        'linked', () async {
      await linkedInBy(peer);
      peripheral.updateConnectionState(
        BlePeripheralConnectionStateChanged(other, false),
      );
      await pumpEventQueue();
      expect(peripheral.advertising, isFalse);
    });

    test('is asked for again on every refresh: the system may have dropped '
        'it', () async {
      await carrier.startAdvertising();
      expect(of('advertise'), hasLength(1));
    });

    test('is withdrawn when the link manager stops it just after the carrier '
        'was disposed, the order its providers go in', () async {
      await carrier.dispose();
      await carrier.stopAdvertising();
      expect(peripheral.advertising, isFalse);
    });

    test('does not come back once the carrier is disposed', () async {
      await carrier.dispose();
      await carrier.startAdvertising();
      expect(of('advertise'), isEmpty);
    });

    test('a carrier disposed while linked leaves it to the next one', () async {
      await carrier.connect(peer);
      await linkedInBy(other);
      log.clear();
      await carrier.dispose();
      await pumpEventQueue();
      expect(of('advertise'), isEmpty);
      expect(of('withdraw'), isEmpty);
    });
  });

  group('a hello, the first write of every session,', () {
    final hello = FrameEncoder.encode(
      NearbyMessageType.hello,
      NearbyHello(
        protocolVersion: NearbyHello.currentProtocolVersion,
        intent: NearbyIntent.sync,
        commitment: Uint8List(32),
      ).toBytes(),
    );

    setUp(() => carrier.startAdvertising());

    test('opens a link again after this device ended the last one, which '
        'other writes do not', () async {
      final first = await linkedInBy(peer);
      await first.close();
      peripheral.write(peer, const [7]);
      await pumpEventQueue();
      expect(incoming, [first]);

      peripheral.write(peer, hello);
      peripheral.write(peer, const [8]);
      await pumpEventQueue();
      expect(incoming, hasLength(2));
      final received = receivedBy(incoming.last);
      await pumpEventQueue();
      expect(received, [...hello, 8]);
    });

    test('takes the place of a link that is still open', () async {
      final first = await linkedInBy(peer);
      final toFirst = receivedBy(first);
      unawaited(first.send(Uint8List.fromList(const [1, 2])));
      log.clear();

      peripheral.write(peer, hello);
      await pumpEventQueue();
      expect(incoming, hasLength(2));
      final second = incoming.last;
      final toSecond = receivedBy(second);
      await expectLater(
        first.send(Uint8List(1)),
        throwsA(isA<NearbyLinkClosed>()),
      );
      expect(peripheral.read(peer), isEmpty, reason: 'meant for the first');

      peripheral.write(peer, const [9]);
      await pumpEventQueue();
      expect(toFirst, [0]);
      expect(toSecond, [...hello, 9]);
      expect(log, isEmpty, reason: 'linked throughout: still not advertised');

      unawaited(second.send(Uint8List.fromList(const [3])));
      expect(peripheral.read(peer), [3]);
    });

    test('takes the place of one that is closing, whose end then leaves the '
        'new link alone', () async {
      final first = await linkedInBy(peer);
      unawaited(first.send(Uint8List(1)));
      final closing = first.close();

      peripheral.write(peer, hello);
      await closing;
      await pumpEventQueue();
      final received = receivedBy(incoming.last);
      peripheral.write(peer, const [9]);
      await pumpEventQueue();
      expect(received, [...hello, 9]);
    });

    test('keeps a held disconnect waiting for the new link', () async {
      final dialled = await carrier.connect(peer);
      await linkedInBy(peer);
      await dialled.close();

      peripheral.write(peer, hello);
      await pumpEventQueue();
      expect(of('disconnect'), isEmpty);

      await incoming.last.close();
      await pumpEventQueue();
      expect(of('disconnect'), ['disconnect $peer']);
    });

    test('says nothing where a subscription names its device', () async {
      build(sharedConnection: false);
      await carrier.startAdvertising();
      final first = await linkedInBy(peer);
      final received = receivedBy(first);
      peripheral.write(peer, hello);
      await pumpEventQueue();
      expect(received, [0, ...hello]);

      await first.close();
      peripheral.write(peer, hello);
      await pumpEventQueue();
      expect(incoming, [first]);
    });
  });

  test('a dial gives up on a disconnect that takes too long, which would '
      'otherwise end the new session, and may be tried again', () async {
    build(hangUpPatience: const Duration(milliseconds: 1));
    await carrier.startAdvertising();
    final first = await carrier.connect(peer);
    final held = central.holdDisconnects = Completer<void>();
    addTearDown(() => held.isCompleted ? null : held.complete());
    final closing = first.close();
    await pumpEventQueue();
    expect(of('disconnect'), ['disconnect $peer']);
    log.clear();

    await expectLater(
      carrier.connect(peer),
      throwsA(isA<NearbyConnectFailed>()),
    );
    await pumpEventQueue();
    expect(of('connect'), isEmpty);
    expect(of('disconnect'), isEmpty);
    expect(peripheral.advertising, isTrue, reason: 'no link is left open');

    held.complete();
    await closing;
    final again = await carrier.connect(peer);
    await expectLater(again.send(Uint8List(1)), completes);
  });

  test('platforms with a connection per link keep hanging up at once and '
      'advertising throughout', () async {
    build(sharedConnection: false);
    await carrier.startAdvertising();
    final dialled = await carrier.connect(peer);
    await linkedInBy(peer);
    await dialled.close();
    await pumpEventQueue();
    expect(log, [
      'advertise',
      'connect $peer',
      'subscribe $peer',
      'disconnect $peer',
    ]);
  });
}
