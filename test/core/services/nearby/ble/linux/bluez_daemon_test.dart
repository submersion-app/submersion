import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/services/nearby/ble/linux/bluez_daemon.dart';
import 'package:submersion/core/services/nearby/ble/linux/bluez_gatt_objects.dart';
import 'package:submersion/core/services/nearby/ble/nearby_gatt.dart';
import 'package:universal_ble/universal_ble.dart';
// ignore: implementation_imports
import 'package:universal_ble/src/universal_ble.g.dart'
    show PeripheralCharacteristic, PeripheralService;

import '../../../../../helpers/wait_until.dart';
import '../../../../../support/fake_bluez.dart';

class _NoRequests implements BluezGattHandler {
  @override
  Uint8List? onRead(String characteristicUuid, BluezRequest request) => null;

  @override
  bool onWrite(
    String characteristicUuid,
    Uint8List value,
    BluezRequest request,
  ) => false;
}

BluezGattApplication _application() => BluezGattApplication(
  PeripheralService(
    uuid: nearbyServiceUuid,
    primary: true,
    characteristics: [
      for (final (uuid, property) in const [
        (nearbyInboxUuid, CharacteristicProperty.write),
        (nearbyOutboxUuid, CharacteristicProperty.read),
        (nearbyDoorbellUuid, CharacteristicProperty.notify),
      ])
        PeripheralCharacteristic(
          uuid: uuid,
          properties: [property],
          permissions: const [PeripheralAttributePermission.readable],
        ),
    ],
  ),
  _NoRequests(),
);

BluezAdvertisementObject _advertisement() =>
    BluezAdvertisementObject(serviceUuids: [nearbyServiceUuid]);

void main() {
  const phone = 'aa:bb:cc:dd:ee:ff';

  BluezDaemon daemonOn(FakeBluez fake, {Duration? timeout}) {
    final daemon = BluezDaemon(
      openBus: fake.openBus,
      timeout: timeout ?? const Duration(seconds: 8),
    );
    addTearDown(daemon.close);
    return daemon;
  }

  test('the first adapter, with what it can do', () async {
    final daemon = daemonOn(await FakeBluez.start());
    final able = (await daemon.adapter())!;
    expect(able.powered, isTrue);
    expect(able.canHost, isTrue);
    expect(able.canAdvertise, isTrue);

    final unableDaemon = daemonOn(
      await FakeBluez.start(
        powered: false,
        gattManager: false,
        advertisingManager: false,
      ),
    );
    final unable = (await unableDaemon.adapter())!;
    expect(unable.powered, isFalse);
    expect(unable.canHost, isFalse);
    expect(unable.canAdvertise, isFalse);
  });

  test('a computer with no adapter has none', () async {
    final fake = await FakeBluez.start();
    await fake.unplugAdapter();
    expect(await daemonOn(fake).adapter(), isNull);
  });

  test('the adapter in use stays in use while the daemon lists it, also when '
      'a newer one is listed first', () async {
    final fake = await FakeBluez.start();
    // Long enough for a loaded machine to answer the calls that are.
    final daemon = daemonOn(fake, timeout: const Duration(seconds: 1));
    Future<String?> inUse() async =>
        (await daemon.adapter())?.path.value.split('/').last;
    expect(await inUse(), 'hci0');

    await fake.plugSecondAdapter();
    expect(await inUse(), 'hci0');

    fake.silent = true;
    await expectLater(
      daemon.registerApplication((await daemon.adapter())!, _application()),
      throwsA(isA<TimeoutException>()),
    );
    fake.silent = false;
    expect(await inUse(), 'hci0', reason: 'the daemon did not go away');

    await fake.unplugAdapter();
    expect(await inUse(), 'hci1');
  });

  test('a stopped daemon is started by the first ask, and left stopped once '
      'it was seen running', () async {
    final fake = await FakeBluez.start();
    final daemon = daemonOn(fake);
    await fake.stopDaemon();
    fake.activatable = true;
    expect(await daemon.adapter(), isNotNull);

    await fake.stopDaemon();
    await expectLater(
      daemon.adapter(),
      throwsA(isA<DBusServiceUnknownException>()),
    );
    expect(fake.isRunning, isFalse);

    await fake.startDaemon();
    expect(await daemon.adapter(), isNotNull);
  });

  // The stand-in's own promise. While the bus still listed a daemon that had
  // hung up, a call to it was never answered (issue #6279).
  test('a stopped daemon is off the bus at once', () async {
    final fake = await FakeBluez.start();
    final bus = fake.openBus();
    addTearDown(bus.close);
    for (var round = 0; round < 20; round++) {
      expect(await bus.nameHasOwner('org.bluez'), isTrue);
      await fake.stopDaemon();
      expect(await bus.nameHasOwner('org.bluez'), isFalse);
      await fake.startDaemon();
    }
  });

  test('registering hands the daemon the whole tree, and unregistering '
      'withdraws it', () async {
    final fake = await FakeBluez.start();
    final daemon = daemonOn(fake);
    final adapter = (await daemon.adapter())!;
    final app = _application();
    final ad = _advertisement();

    await daemon.registerApplication(adapter, app);
    await daemon.registerAdvertisement(adapter, ad);
    expect(fake.serviceCount, 1);
    expect(fake.characteristicCount, 3);
    expect(fake.advertisement!['Discoverable'], const DBusBoolean(true));

    await daemon.unregisterAdvertisement(adapter, ad);
    await daemon.unregisterApplication(adapter, app);
    expect(fake.application, isNull);
    expect(fake.advertisement, isNull);

    // Nothing is left exported, so the same paths are free again.
    await daemon.registerApplication(adapter, _application());
    expect(fake.characteristicCount, 3);
  });

  test('a daemon that already has it is not an error', () async {
    final fake = await FakeBluez.start();
    final daemon = daemonOn(fake);
    final adapter = (await daemon.adapter())!;
    fake
      ..refuseApplication = 'org.bluez.Error.AlreadyExists'
      ..refuseAdvertisement = 'org.bluez.Error.AlreadyExists';

    await daemon.registerApplication(adapter, _application());
    await daemon.registerAdvertisement(adapter, _advertisement());
  });

  test('a refusal carries the daemon\'s error name, and leaves nothing '
      'behind', () async {
    final fake = await FakeBluez.start();
    final daemon = daemonOn(fake);
    final adapter = (await daemon.adapter())!;

    for (final name in const [
      'org.bluez.Error.NotPermitted',
      'org.freedesktop.DBus.Error.AccessDenied',
    ]) {
      fake
        ..refuseApplication = name
        ..refuseAdvertisement = name;
      final refused = throwsA(
        isA<BluezRefused>().having((e) => e.errorName, 'errorName', name),
      );
      await expectLater(
        daemon.registerApplication(adapter, _application()),
        refused,
      );
      await expectLater(
        daemon.registerAdvertisement(adapter, _advertisement()),
        refused,
      );
    }

    fake
      ..refuseApplication = null
      ..refuseAdvertisement = null;
    await daemon.registerApplication(adapter, _application());
    await daemon.registerAdvertisement(adapter, _advertisement());
    expect(fake.characteristicCount, 3);
  });

  test('an adapter that is not ready did not refuse', () async {
    final fake = await FakeBluez.start();
    final daemon = daemonOn(fake);
    final adapter = (await daemon.adapter())!;
    fake.refuseAdvertisement = 'org.bluez.Error.NotReady';

    await expectLater(
      daemon.registerAdvertisement(adapter, _advertisement()),
      throwsA(isA<DBusMethodResponseException>()),
    );
  });

  test('no daemon is not a refusal, and it is found once it starts', () async {
    final fake = await FakeBluez.start();
    final daemon = daemonOn(fake);
    await fake.stopDaemon();
    await expectLater(
      daemon.adapter(),
      throwsA(isA<DBusServiceUnknownException>()),
    );

    await fake.startDaemon();
    expect(await daemon.adapter(), isNotNull);
  });

  test('no system bus fails, and is tried afresh each time', () async {
    final missing = p.join(Directory.systemTemp.path, 'no_such_bus_3732');
    var opened = 0;
    final daemon = BluezDaemon(
      openBus: () {
        opened++;
        return DBusClient(
          DBusAddress.unix(path: missing),
          authClient: DBusAuthClient(uid: '0'),
        );
      },
    );
    addTearDown(daemon.close);

    await expectLater(daemon.adapter(), throwsA(isA<SocketException>()));
    await expectLater(daemon.adapter(), throwsA(isA<SocketException>()));
    expect(opened, 2);
  });

  test('a silent daemon ends in a timeout, holds nothing, and works again '
      'when it answers', () async {
    final fake = await FakeBluez.start();
    // Long enough for a loaded machine to answer the calls that are.
    final daemon = daemonOn(fake, timeout: const Duration(seconds: 1));
    final adapter = (await daemon.adapter())!;
    final events = <BluezEvent>[];
    daemon.events.listen(events.add);

    fake.silent = true;
    await expectLater(
      daemon.registerApplication(adapter, _application()),
      throwsA(isA<TimeoutException>()),
    );
    expect(events, [isA<BluezLost>()]);

    fake.silent = false;
    final again = (await daemon.adapter())!;
    await daemon.registerApplication(again, _application());
    expect(fake.characteristicCount, 3);
  });

  group('events', () {
    late FakeBluez fake;
    late BluezDaemon daemon;
    late List<BluezEvent> events;

    setUp(() async {
      fake = await FakeBluez.start();
      daemon = daemonOn(fake);
      events = [];
      daemon.events.listen(events.add);
      await daemon.adapter();
    });

    Future<void> next(Matcher expected) async {
      await waitUntil(() async => events.isNotEmpty);
      expect(events, [expected]);
      events.clear();
    }

    Matcher power(bool on) =>
        isA<BluezPowerChanged>().having((e) => e.powered, 'powered', on);
    Matcher link(bool up) => isA<BluezDeviceConnection>()
        .having((e) => e.deviceId, 'deviceId', phone)
        .having((e) => e.connected, 'connected', up);

    test('Bluetooth switched off and on', () async {
      await fake.setPowered(false);
      await next(power(false));
      await fake.setPowered(true);
      await next(power(true));
    });

    test('a device coming, going and being forgotten', () async {
      await fake.connect(phone);
      await next(link(true));
      await fake.disconnect(phone);
      await next(link(false));
      await fake.connect(phone);
      await next(link(true));
      await fake.removeDevice(phone);
      await next(
        isA<BluezDeviceForgotten>().having((e) => e.deviceId, 'id', phone),
      );
    });

    test('the daemon stopping', () async {
      await fake.stopDaemon();
      await next(isA<BluezLost>());
    });

    test('the adapter being unplugged', () async {
      await fake.unplugAdapter();
      await next(isA<BluezLost>());
    });
  });
}
