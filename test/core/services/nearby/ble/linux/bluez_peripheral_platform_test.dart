import 'dart:typed_data';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/nearby/ble/linux/bluez_daemon.dart';
import 'package:submersion/core/services/nearby/ble/linux/bluez_peripheral_platform.dart';
import 'package:submersion/core/services/nearby/ble/nearby_gatt.dart';
import 'package:submersion/core/services/nearby/nearby_carrier.dart';
import 'package:universal_ble/universal_ble.dart';
// ignore: implementation_imports
import 'package:universal_ble/src/universal_ble.g.dart'
    show PeripheralCharacteristic, PeripheralService;

import '../../../../../helpers/wait_until.dart';
import '../../../../../support/fake_bluez.dart';

PeripheralService _service() => PeripheralService(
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
);

void main() {
  const phone = 'aa:bb:cc:dd:ee:ff';
  final notFindable = throwsA(isA<NearbyNotFindable>());
  final failsQuietly = throwsA(isNot(isA<NearbyNotFindable>()));

  BluezPeripheralPlatform platformOn(FakeBluez fake, {Duration? timeout}) {
    final platform = BluezPeripheralPlatform(
      daemon: BluezDaemon(
        openBus: fake.openBus,
        timeout: timeout ?? const Duration(seconds: 8),
      ),
    );
    addTearDown(platform.dispose);
    return platform;
  }

  Future<void> advertise(BluezPeripheralPlatform platform) =>
      platform.startAdvertising(services: [nearbyServiceUuid]);

  Future<BluezPeripheralPlatform> hosting(FakeBluez fake) async {
    final platform = platformOn(fake)
      ..setWriteRequestHandler((_, _, _, _) => null)
      ..setReadRequestHandler(
        (_, _, _, _) => PeripheralReadRequestResult(value: Uint8List(0)),
      );
    await platform.clearServices();
    await platform.addService(_service());
    await advertise(platform);
    return platform;
  }

  /// Every connection change [platform] reports from now on.
  List<(String, bool)> connectionsOf(BluezPeripheralPlatform platform) {
    final seen = <(String, bool)>[];
    final sub = platform.connectionStateStream.listen(
      (e) => seen.add((e.deviceId, e.connected)),
    );
    addTearDown(sub.cancel);
    return seen;
  }

  test('nothing touches the bus until asked', () async {
    final fake = await FakeBluez.start();
    platformOn(fake)
      ..setWriteRequestHandler((_, _, _, _) => null)
      ..setReadRequestHandler((_, _, _, _) => null);
    await pumpEventQueue();
    expect(fake.opened, 0);
  });

  group('availability', () {
    test('ready and off follow the adapter\'s power', () async {
      final fake = await FakeBluez.start();
      final platform = platformOn(fake);
      expect(
        await platform.getAvailabilityState(),
        PeripheralReadinessState.ready,
      );
      await fake.setPowered(false);
      expect(
        await platform.getAvailabilityState(),
        PeripheralReadinessState.bluetoothOff,
      );
    });

    test('unsupported without an adapter, and without a daemon', () async {
      final fake = await FakeBluez.start();
      final platform = platformOn(fake);
      await fake.unplugAdapter();
      expect(
        await platform.getAvailabilityState(),
        PeripheralReadinessState.unsupported,
      );
      await fake.stopDaemon();
      expect(
        await platform.getAvailabilityState(),
        PeripheralReadinessState.unsupported,
      );
    });

    test('changes are what the daemon announces, not what a call that went '
        'unanswered shows: the link asks again on every change', () async {
      final fake = await FakeBluez.start();
      final platform = platformOn(fake, timeout: const Duration(seconds: 1));
      await platform.addService(_service());
      final changes = <AvailabilityState>[];
      final sub = platform.availabilityChanges.listen(changes.add);
      addTearDown(sub.cancel);

      fake.silent = true;
      await expectLater(advertise(platform), failsQuietly);
      await pumpEventQueue();
      expect(changes, isEmpty);

      fake.silent = false;
      await fake.stopDaemon();
      await waitUntil(() async => changes.isNotEmpty);
      expect(changes, everyElement(AvailabilityState.unsupported));
      await fake.startDaemon();
      await waitUntil(() async => changes.last == AvailabilityState.poweredOn);
    });
  });

  test(
    'hosts the service, then advertises it so a scanning BlueZ sees it',
    () async {
      final fake = await FakeBluez.start();
      final platform = await hosting(fake);

      expect(fake.serviceCount, 1);
      expect(fake.characteristicCount, 3);
      expect(fake.advertisement!['Discoverable'], const DBusBoolean(true));
      expect(
        fake.advertisement!['ServiceUUIDs'],
        DBusArray.string([nearbyServiceUuid]),
      );
      expect(await platform.getServices(), [nearbyServiceUuid]);
      expect(
        await platform.getAdvertisingState(),
        PeripheralAdvertisingState.advertising,
      );
    },
  );

  test(
    'advertising again changes nothing: the link asks on every refresh',
    () async {
      final fake = await FakeBluez.start();
      final platform = await hosting(fake);
      await Future.wait([advertise(platform), advertise(platform)]);
      expect(fake.applicationRegistrations, 1);
      expect(fake.advertisementRegistrations, 1);
    },
  );

  test(
    'stopping takes the advertisement down and leaves the service',
    () async {
      final fake = await FakeBluez.start();
      final platform = await hosting(fake);

      await platform.stopAdvertising();
      expect(fake.advertisement, isNull);
      expect(fake.characteristicCount, 3);

      await advertise(platform);
      expect(fake.advertisement, isNotNull);
      expect(fake.applicationRegistrations, 1);
    },
  );

  test('clearing the service', () async {
    final fake = await FakeBluez.start();
    // With nothing hosted, on a bus never opened.
    await platformOn(fake).clearServices();
    expect(fake.opened, 0);

    final platform = await hosting(fake);
    await platform.clearServices();
    expect(fake.application, isNull);
    expect(await platform.getServices(), isEmpty);
    await platform.addService(_service());
    expect(fake.characteristicCount, 3);
  });

  test('removing a service withdraws that one and no other', () async {
    final fake = await FakeBluez.start();
    final platform = await hosting(fake);
    await platform.removeService(nearbyInboxUuid);
    expect(fake.serviceCount, 1);

    await platform.removeService(nearbyServiceUuid);
    expect(fake.application, isNull);
    expect(await platform.getServices(), isEmpty);
    await expectLater(
      platform.updateCharacteristicValue(
        characteristicId: nearbyDoorbellUuid,
        value: Uint8List(1),
      ),
      throwsStateError,
    );
  });

  test('requests reach the carrier\'s handlers, and a new MTU is reported '
      'once', () async {
    final fake = await FakeBluez.start();
    final platform = await hosting(fake);
    final writes = <(String, String, List<int>)>[];
    final mtus = <(String, int)>[];
    final sub = platform.mtuChangedStream.listen(
      (e) => mtus.add((e.deviceId, e.mtu)),
    );
    addTearDown(sub.cancel);
    platform
      ..setWriteRequestHandler((deviceId, uuid, offset, value) {
        writes.add((deviceId, uuid, value!));
        return null;
      })
      ..setReadRequestHandler(
        (deviceId, uuid, offset, value) => PeripheralReadRequestResult(
          value: Uint8List.fromList([deviceId == phone ? 1 : 0, offset]),
        ),
      );

    await fake.connect(phone);
    await fake.write(phone, nearbyInboxUuid, const [5, 6], mtu: 247);
    expect(await fake.read(phone, nearbyOutboxUuid, mtu: 247, offset: 3), [
      1,
      3,
    ]);

    expect(writes, hasLength(1));
    expect(writes.single.$1, phone);
    expect(writes.single.$2, nearbyInboxUuid);
    expect(writes.single.$3, [5, 6]);
    expect(mtus, [(phone, 247)]);
  });

  test('requests fail while no carrier handles them', () async {
    final fake = await FakeBluez.start();
    final platform = await hosting(fake);
    platform
      ..setWriteRequestHandler(null)
      ..setReadRequestHandler(null);
    await fake.connect(phone);

    final refused = throwsA(isA<DBusMethodResponseException>());
    await expectLater(fake.write(phone, nearbyInboxUuid, const [1]), refused);
    await expectLater(fake.read(phone, nearbyOutboxUuid), refused);
  });

  test(
    'the notify limit is the MTU less its header, while connected',
    () async {
      final fake = await FakeBluez.start();
      final platform = await hosting(fake);
      final connections = connectionsOf(platform);
      expect(await platform.getMaximumNotifyLength(phone), isNull);

      await fake.connect(phone);
      await fake.write(phone, nearbyInboxUuid, const [1], mtu: 247);
      expect(await platform.getMaximumNotifyLength(phone), 244);

      await fake.disconnect(phone);
      await waitUntil(() async => connections.contains((phone, false)));
      expect(await platform.getMaximumNotifyLength(phone), isNull);
    },
  );

  test('a new value rings the doorbell', () async {
    final fake = await FakeBluez.start();
    final platform = await hosting(fake);
    await platform.updateCharacteristicValue(
      characteristicId: nearbyDoorbellUuid,
      value: Uint8List.fromList(const [1]),
      deviceId: phone,
    );
    await waitUntil(() async => fake.rings == 1);
  });

  test(
    'a device leaving is reported, also when the daemon forgets it',
    () async {
      final fake = await FakeBluez.start();
      final platform = await hosting(fake);
      final connections = connectionsOf(platform);

      await fake.connect(phone);
      await fake.disconnect(phone);
      await fake.connect(phone);
      await fake.removeDevice(phone);
      await waitUntil(() async => connections.length == 4);
      expect(connections, [
        (phone, true),
        (phone, false),
        (phone, true),
        (phone, false),
      ]);
    },
  );

  test('a device that was only sighted has not left when the daemon forgets '
      'it: every one of those would ask for the advertisement again', () async {
    final fake = await FakeBluez.start();
    final platform = await hosting(fake);
    final connections = connectionsOf(platform);

    await fake.sight('11:22:33:44:55:66');
    await fake.removeDevice('11:22:33:44:55:66');
    // Reported after it, so nothing is on its way any more.
    await fake.connect(phone);
    await waitUntil(() async => connections.contains((phone, true)));
    expect(connections, [(phone, true)]);
  });

  test('a subscription, which names no device, reports the only connected '
      'one as connected again and opens nothing', () async {
    final fake = await FakeBluez.start();
    final platform = await hosting(fake);
    await fake.connect(phone);
    await fake.write(phone, nearbyInboxUuid, const [1]);
    final connections = connectionsOf(platform);
    var subscriptions = 0;
    final sub = platform.characteristicSubscriptionStream.listen(
      (_) => subscriptions++,
    );
    addTearDown(sub.cancel);

    await fake.startNotify(nearbyDoorbellUuid);
    await pumpEventQueue();
    expect(connections, [(phone, true)]);
    expect(subscriptions, 0);
  });

  test('a subscription while several devices are connected reports none: it '
      'would reopen a session of one that did not subscribe', () async {
    const other = '11:22:33:44:55:66';
    final fake = await FakeBluez.start();
    final platform = await hosting(fake);
    final connections = connectionsOf(platform);
    await fake.connect(phone);
    await fake.connect(other);
    await waitUntil(() async => connections.length == 2);

    await fake.startNotify(nearbyDoorbellUuid);
    await pumpEventQueue();
    expect(connections, [(phone, true), (other, true)]);

    await fake.disconnect(other);
    await waitUntil(() async => connections.length == 3);
    await fake.startNotify(nearbyDoorbellUuid);
    await waitUntil(() async => connections.length == 4);
    expect(connections.skip(2), [(other, false), (phone, true)]);
  });

  test('a write on the heels of a subscription is handled after it: BlueZ '
      'does not wait for the answer to one before sending the other', () async {
    final fake = await FakeBluez.start();
    final platform = await hosting(fake);
    await fake.connect(phone);
    await fake.write(phone, nearbyInboxUuid, const [1]);
    final order = <String>[];
    final sub = platform.connectionStateStream.listen(
      (_) => order.add('subscribed'),
    );
    addTearDown(sub.cancel);
    platform.setWriteRequestHandler((_, _, _, value) {
      order.add('write ${value!.single}');
      return null;
    });

    await Future.wait([
      fake.startNotify(nearbyDoorbellUuid),
      fake.write(phone, nearbyInboxUuid, const [2]),
      fake.write(phone, nearbyInboxUuid, const [3]),
    ]);
    expect(order, ['subscribed', 'write 2', 'write 3']);
  });

  group('starting again', () {
    test('after Bluetooth was switched off and on', () async {
      final fake = await FakeBluez.start();
      final platform = await hosting(fake);
      await fake.setPowered(false);
      await waitUntil(
        () async =>
            await platform.getAdvertisingState() ==
            PeripheralAdvertisingState.idle,
      );
      await fake.setPowered(true);
      expect(fake.advertisement, isNull);

      await advertise(platform);
      expect(fake.advertisement, isNotNull);
      expect(fake.characteristicCount, 3);
    });

    Future<void> comesBack(
      Future<void> Function(FakeBluez) go,
      Future<void> Function(FakeBluez) back,
    ) async {
      final fake = await FakeBluez.start();
      final platform = await hosting(fake);
      await fake.connect(phone);
      await fake.write(phone, nearbyInboxUuid, const [1]);
      final connections = connectionsOf(platform);

      await go(fake);
      await waitUntil(() async => connections.contains((phone, false)));
      await expectLater(advertise(platform), failsQuietly);

      await back(fake);
      await advertise(platform);
      expect(fake.advertisement, isNotNull);
      expect(fake.characteristicCount, 3);
    }

    test('after the daemon restarted', () async {
      await comesBack((f) => f.stopDaemon(), (f) => f.startDaemon());
    });

    test('after the adapter was unplugged and plugged back in', () async {
      await comesBack((f) => f.unplugAdapter(), (f) => f.plugAdapter());
    });
  });

  group('a computer that cannot be found', () {
    test('has no GATT server, or no LE advertising', () async {
      for (final fake in [
        await FakeBluez.start(gattManager: false),
        await FakeBluez.start(advertisingManager: false),
      ]) {
        final platform = platformOn(fake);
        await expectLater(platform.addService(_service()), notFindable);
        await expectLater(advertise(platform), notFindable);
      }
    });

    test('is refused the service', () async {
      final fake = await FakeBluez.start()
        ..refuseApplication = 'org.bluez.Error.NotPermitted';
      final platform = platformOn(fake);
      await expectLater(platform.addService(_service()), notFindable);
      await expectLater(advertise(platform), notFindable);

      fake.refuseApplication = null;
      await advertise(platform);
      expect(fake.advertisement, isNotNull);
    });

    test('is refused the advertisement', () async {
      final fake = await FakeBluez.start()
        ..refuseAdvertisement = 'org.bluez.Error.NotPermitted';
      final platform = platformOn(fake);
      await platform.addService(_service());
      await expectLater(advertise(platform), notFindable);

      fake.refuseAdvertisement = null;
      await advertise(platform);
      expect(fake.advertisement, isNotNull);
    });
  });

  group('a failure that says nothing about this computer', () {
    test('no service was added: there is nothing to advertise', () async {
      final fake = await FakeBluez.start();
      await expectLater(advertise(platformOn(fake)), throwsStateError);
      expect(fake.advertisement, isNull);
      expect(fake.opened, 0);
    });

    test('no daemon', () async {
      final fake = await FakeBluez.start();
      final platform = platformOn(fake);
      await fake.stopDaemon();
      await expectLater(platform.addService(_service()), failsQuietly);
      await expectLater(advertise(platform), failsQuietly);
    });

    test('Bluetooth is off', () async {
      final fake = await FakeBluez.start(powered: false);
      final platform = platformOn(fake);
      await expectLater(platform.addService(_service()), failsQuietly);
      await expectLater(advertise(platform), failsQuietly);
    });

    test('Bluetooth goes off as the daemon is asked', () async {
      final fake = await FakeBluez.start();
      final platform = await hosting(fake);
      await platform.stopAdvertising();
      fake.powerOffAtNextAdvertisement = true;
      await expectLater(advertise(platform), failsQuietly);
    });

    test('the daemon does not answer, and the next start works', () async {
      final fake = await FakeBluez.start();
      final platform = platformOn(fake, timeout: const Duration(seconds: 1));
      await platform.addService(_service());
      fake.silent = true;
      await expectLater(advertise(platform), failsQuietly);

      fake.silent = false;
      await advertise(platform);
      expect(fake.advertisement, isNotNull);
      expect(fake.characteristicCount, 3);
    });
  });
}
