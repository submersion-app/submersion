import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/nearby/ble/ble_nearby_carrier.dart';
import 'package:submersion/core/services/nearby/ble/linux/bluez_daemon.dart';
import 'package:submersion/core/services/nearby/ble/linux/bluez_peripheral_platform.dart';
import 'package:submersion/core/services/nearby/ble/nearby_gatt.dart';
import 'package:submersion/core/services/nearby/nearby_carrier.dart';
import 'package:submersion/core/services/nearby/nearby_frame.dart';
import 'package:submersion/core/services/nearby/nearby_session.dart';
import 'package:universal_ble/universal_ble.dart';

import '../../../../../support/fake_bluez.dart';
import '../../../../../support/memory_nearby_secrets.dart';
import '../../../../../support/nearby_session_harness.dart';

/// A device that dialled this computer, as BlueZ shows it: it writes the
/// inbox and reads the outbox, and nothing else.
class _DialledIn implements NearbyEndpoint {
  _DialledIn(this._fake, this.transportId) {
    unawaited(_read());
  }

  static const _mtu = 247;

  final FakeBluez _fake;
  final _inbound = StreamController<Uint8List>();
  bool _closed = false;

  @override
  final String transportId;

  @override
  bool get isInitiator => true;

  @override
  Stream<Uint8List> get inbound => _inbound.stream;

  Future<void> _read() async {
    while (!_closed) {
      final chunk = await _fake.read(transportId, nearbyOutboxUuid, mtu: _mtu);
      if (_closed) return;
      if (chunk.isNotEmpty) {
        _inbound.add(chunk);
      } else {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }
  }

  @override
  Future<void> send(Uint8List bytes) async {
    const size = _mtu - 3;
    for (var at = 0; at < bytes.length; at += size) {
      await _fake.write(
        transportId,
        nearbyInboxUuid,
        bytes.sublist(at, math.min(at + size, bytes.length)),
        mtu: _mtu,
      );
    }
  }

  @override
  Future<void> close() async {
    _closed = true;
    await _inbound.close();
  }
}

/// The whole path a device that finds a Linux computer takes, short of the
/// radio (issue #3732): D-Bus, the backend, the plugin and the carrier.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const phone = 'aa:bb:cc:dd:ee:ff';

  late FakeBluez fake;
  late BleNearbyCarrier carrier;

  setUp(() async {
    fake = await FakeBluez.start();
    UniversalBlePeripheral.setInstance(
      BluezPeripheralPlatform(daemon: BluezDaemon(openBus: fake.openBus)),
    );
    addTearDown(
      () => UniversalBlePeripheral.setInstance(
        UniversalBlePeripheralUnsupported(),
      ),
    );
    carrier = BleNearbyCarrier(
      canAdvertise: true,
      needsPermission: false,
      sharedConnection: true,
    );
    addTearDown(carrier.dispose);
    await carrier.startAdvertising();
    await fake.connect(phone);
  });

  /// Pairs [phone] with this computer over a new link, and returns the link
  /// as this computer sees it once both have confirmed.
  Future<(NearbyEndpoint, NearbyEndpoint)> pair() async {
    final accepted = carrier.incoming.first.then(
      (endpoint) async => (
        endpoint,
        await NearbySession(
              endpoint: endpoint,
              identity: nearbySessionIdentity(
                'L',
                epoch: 'e',
                hasDives: true,
                schema: 319,
              ),
              secrets: MemoryNearbySecrets(),
            ).accept(allowPairing: true)
            as NearbyIncomingPairing,
      ),
    );
    final dialledIn = _DialledIn(fake, phone);
    addTearDown(dialledIn.close);
    await fake.startNotify(nearbyDoorbellUuid);
    final outgoing = await NearbySession(
      endpoint: dialledIn,
      identity: nearbySessionIdentity(
        'P',
        epoch: 'e',
        hasDives: true,
        schema: 319,
      ),
      secrets: MemoryNearbySecrets(),
    ).openPairing();
    final (endpoint, incoming) = await accepted;

    expect(outgoing.code, incoming.pairing.code);
    final [there, here] = await Future.wait([
      outgoing.confirm(),
      incoming.pairing.confirm(),
    ]);
    expect(there.peer.deviceId, 'L');
    expect(here.peer.deviceId, 'P');

    final got = there.messages.first;
    final body = Uint8List.fromList(utf8.encode('x' * 5000));
    await here.send(NearbyMessageType.watermarks, body);
    expect((await got).body, body);
    return (dialledIn, endpoint);
  }

  test('a device that finds this computer pairs with it, and bytes cross '
      'both ways', () async {
    await pair();
    expect(fake.rings, greaterThan(0), reason: 'the doorbell');
    expect(fake.advertisement, isNull, reason: 'withdrawn while linked');
  });

  test('a second session over the same connection works, and this computer '
      'can be found again after each', () async {
    for (var session = 0; session < 2; session++) {
      final (there, here) = await pair();
      await there.close();
      await here.close();
      // Closed here, the first session's trailing writes open nothing.
      await fake.write(phone, nearbyInboxUuid, const [0]);
      await carrier.startAdvertising();
      expect(fake.advertisement, isNotNull);
    }
  });

  test('a second session over the same connection works while another device '
      'is connected', () async {
    await fake.connect('11:22:33:44:55:66');
    for (var session = 0; session < 2; session++) {
      final (there, here) = await pair();
      await there.close();
      await here.close();
    }
  });

  test('a device that left without a word and dials again gets a new '
      'session', () async {
    final (there, here) = await pair();
    // Its app was closed: nothing says so while the connection stays up.
    await there.close();
    final (_, again) = await pair();
    expect(again, isNot(same(here)));
  });
}
