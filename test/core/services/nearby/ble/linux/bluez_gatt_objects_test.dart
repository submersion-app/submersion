import 'dart:typed_data';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/nearby/ble/linux/bluez_gatt_objects.dart';
import 'package:submersion/core/services/nearby/ble/nearby_gatt.dart';
import 'package:universal_ble/universal_ble.dart';
// ignore: implementation_imports
import 'package:universal_ble/src/universal_ble.g.dart'
    show PeripheralCharacteristic, PeripheralService;

/// Records what the daemon asked, and answers with what the test set.
class _Handler implements BluezGattHandler {
  final reads = <(String, BluezRequest)>[];
  final writes = <(String, Uint8List, BluezRequest)>[];
  final notifies = <String>[];
  Uint8List? answer = Uint8List(0);
  bool accept = true;

  @override
  Uint8List? onRead(String characteristicUuid, BluezRequest request) {
    reads.add((characteristicUuid, request));
    return answer;
  }

  @override
  bool onWrite(
    String characteristicUuid,
    Uint8List value,
    BluezRequest request,
  ) {
    writes.add((characteristicUuid, value, request));
    return accept;
  }

  @override
  void onStartNotify(String characteristicUuid) =>
      notifies.add(characteristicUuid);
}

void main() {
  const chrc = 'org.bluez.GattCharacteristic1';
  final device = DBusObjectPath('/org/bluez/hci0/dev_AA_BB_CC_DD_EE_FF');

  late _Handler handler;
  late BluezGattApplication app;

  setUp(() {
    handler = _Handler();
    app = BluezGattApplication(
      PeripheralService(
        uuid: nearbyServiceUuid,
        primary: true,
        characteristics: [
          PeripheralCharacteristic(
            uuid: nearbyInboxUuid,
            properties: const [
              CharacteristicProperty.write,
              CharacteristicProperty.writeWithoutResponse,
            ],
            permissions: const [PeripheralAttributePermission.writeable],
          ),
          PeripheralCharacteristic(
            uuid: nearbyOutboxUuid,
            properties: const [CharacteristicProperty.read],
            permissions: const [PeripheralAttributePermission.readable],
          ),
          PeripheralCharacteristic(
            uuid: nearbyDoorbellUuid,
            properties: const [CharacteristicProperty.notify],
            permissions: const [PeripheralAttributePermission.readable],
          ),
        ],
      ),
      handler,
    );
  });

  Future<DBusMethodResponse> call(
    String uuid,
    String method,
    List<DBusValue> values,
  ) => app
      .characteristic(uuid)!
      .handleMethodCall(
        DBusMethodCall(
          sender: ':1.1',
          interface: chrc,
          name: method,
          values: values,
        ),
      );

  DBusDict options({bool withDevice = true, int? mtu, int? offset}) =>
      DBusDict.stringVariant({
        if (withDevice) 'device': device,
        if (mtu != null) 'mtu': DBusUint16(mtu),
        if (offset != null) 'offset': DBusUint16(offset),
      });

  test('a device path gives the address the scanner reports', () {
    expect(bluezDeviceAddress(device), 'aa:bb:cc:dd:ee:ff');
    expect(bluezDeviceAddress(DBusObjectPath('/org/bluez/hci0')), isNull);
    expect(
      bluezDeviceAddress(
        DBusObjectPath('/org/bluez/hci0/dev_AA_BB_CC_DD_EE_FF/service0001'),
      ),
      isNull,
      reason: 'a service of the device is not the device',
    );
  });

  test('the tree is what RegisterApplication reads', () {
    expect(app.root.isObjectManager, isTrue);
    expect(app.objects.first, same(app.root));
    expect(app.objects, hasLength(5));

    final service = app.objects[1];
    expect(service.path.value, startsWith('${app.root.path.value}/'));
    expect(service.interfacesAndProperties, {
      'org.bluez.GattService1': {
        'UUID': const DBusString(nearbyServiceUuid),
        'Primary': const DBusBoolean(true),
      },
    });

    for (final uuid in [
      nearbyInboxUuid,
      nearbyOutboxUuid,
      nearbyDoorbellUuid,
    ]) {
      final object = app.characteristic(uuid)!;
      expect(object.path.value, startsWith('${service.path.value}/'));
      final properties = object.interfacesAndProperties[chrc]!;
      expect(properties['UUID'], DBusString(uuid));
      expect(properties['Service'], service.path);
    }
  });

  test('each characteristic declares only what it is used for', () {
    List<String> flags(String uuid) => app
        .characteristic(uuid)!
        .interfacesAndProperties[chrc]!['Flags']!
        .asStringArray()
        .toList();

    expect(flags(nearbyInboxUuid), ['write', 'write-without-response']);
    expect(flags(nearbyOutboxUuid), ['read']);
    expect(flags(nearbyDoorbellUuid), ['notify']);
  });

  test('a characteristic that indicates says so, and one property BlueZ has '
      'no flag for is left out', () {
    final object = BluezCharacteristicObject(
      DBusObjectPath('/service/char'),
      servicePath: DBusObjectPath('/service'),
      characteristic: PeripheralCharacteristic(
        uuid: nearbyDoorbellUuid,
        properties: const [
          CharacteristicProperty.broadcast,
          CharacteristicProperty.indicate,
        ],
        permissions: const [PeripheralAttributePermission.readable],
      ),
      handler: handler,
    );

    expect(
      object.interfacesAndProperties[chrc]!['Flags'],
      DBusArray.string(const ['indicate']),
    );
  });

  test('a read names the device, its MTU and the offset', () async {
    handler.answer = Uint8List.fromList(const [7, 8, 9]);

    final response = await call(nearbyOutboxUuid, 'ReadValue', [
      options(mtu: 247, offset: 5),
    ]);

    expect(response, isA<DBusMethodSuccessResponse>());
    expect(response.returnValues.single.asByteArray(), [7, 8, 9]);
    final (uuid, request) = handler.reads.single;
    expect(uuid, nearbyOutboxUuid);
    expect(request.deviceId, 'aa:bb:cc:dd:ee:ff');
    expect(request.mtu, 247);
    expect(request.offset, 5);
  });

  test('a write passes its value on', () async {
    final response = await call(nearbyInboxUuid, 'WriteValue', [
      DBusArray.byte(const [1, 2, 3]),
      options(),
    ]);

    expect(response, isA<DBusMethodSuccessResponse>());
    final (uuid, value, request) = handler.writes.single;
    expect(uuid, nearbyInboxUuid);
    expect(value, [1, 2, 3]);
    expect(request.deviceId, 'aa:bb:cc:dd:ee:ff');
    expect(request.mtu, isNull);
    expect(request.offset, 0);
  });

  test(
    'a write past the start of the value is refused: the link sends '
    'none, and taking it for the next chunk would corrupt the stream',
    () async {
      final response = await call(nearbyInboxUuid, 'WriteValue', [
        DBusArray.byte(const [1]),
        options(offset: 4),
      ]);

      expect(
        (response as DBusMethodErrorResponse).errorName,
        'org.bluez.Error.InvalidOffset',
      );
      expect(handler.writes, isEmpty);
    },
  );

  test('a request the link refuses fails', () async {
    handler
      ..answer = null
      ..accept = false;

    for (final response in [
      await call(nearbyOutboxUuid, 'ReadValue', [options()]),
      await call(nearbyInboxUuid, 'WriteValue', [
        DBusArray.byte(const [1]),
        options(),
      ]),
    ]) {
      expect(
        (response as DBusMethodErrorResponse).errorName,
        'org.bluez.Error.Failed',
      );
    }
  });

  test('a request that names no device fails: there is no link to give it '
      'to', () async {
    for (final response in [
      await call(nearbyOutboxUuid, 'ReadValue', [options(withDevice: false)]),
      await call(nearbyInboxUuid, 'WriteValue', [
        DBusArray.byte(const [1]),
        options(withDevice: false),
      ]),
    ]) {
      expect(
        (response as DBusMethodErrorResponse).errorName,
        'org.bluez.Error.Failed',
      );
    }
    expect(handler.reads, isEmpty);
    expect(handler.writes, isEmpty);
  });

  test('subscribing is accepted and reported', () async {
    expect(
      await call(nearbyDoorbellUuid, 'StartNotify', const []),
      isA<DBusMethodSuccessResponse>(),
    );
    expect(
      await call(nearbyDoorbellUuid, 'StopNotify', const []),
      isA<DBusMethodSuccessResponse>(),
    );
    expect(handler.notifies, [nearbyDoorbellUuid]);
  });

  test('a method the object does not have is refused', () async {
    expect(
      await call(nearbyInboxUuid, 'AcquireWrite', [options()]),
      isA<DBusMethodErrorResponse>(),
    );
  });

  test('every object gives its properties one interface at a time, and '
      'nothing for an interface it does not have', () async {
    final ad = BluezAdvertisementObject(serviceUuids: [nearbyServiceUuid]);
    for (final object in [...app.objects.skip(1), ad]) {
      final MapEntry(key: interface, value: properties) =
          object.interfacesAndProperties.entries.single;
      Future<Map<String, DBusValue>> ask(String interface) async =>
          (await object.getAllProperties(
            interface,
          )).returnValues.single.asStringVariantDict();
      expect(await ask(interface), properties);
      expect(await ask('org.bluez.Other1'), isEmpty);
    }

    for (final (interface, name) in const [
      ('org.bluez.LEAdvertisement1', 'Timeout'),
      ('org.bluez.Other1', 'Type'),
    ]) {
      expect(
        await ad.getProperty(interface, name),
        isA<DBusMethodErrorResponse>(),
      );
    }
    for (final object in [app.objects.last, ad]) {
      expect(
        await object.handleMethodCall(
          const DBusMethodCall(
            sender: ':1.1',
            interface: 'org.bluez.Other1',
            name: 'Release',
          ),
        ),
        isA<DBusMethodErrorResponse>(),
      );
    }
  });

  test('the advertisement can be found by a scanning BlueZ, and names '
      'nobody', () async {
    final ad = BluezAdvertisementObject(serviceUuids: [nearbyServiceUuid]);
    final response = await ad.getAllProperties('org.bluez.LEAdvertisement1');
    final properties = response.returnValues.single.asStringVariantDict();

    expect(properties, {
      'Type': const DBusString('peripheral'),
      'ServiceUUIDs': DBusArray.string([nearbyServiceUuid]),
      'Discoverable': const DBusBoolean(true),
    });
    expect(
      (await ad.getProperty(
        'org.bluez.LEAdvertisement1',
        'Type',
      )).returnValues.single,
      const DBusVariant(DBusString('peripheral')),
    );
    expect(
      await ad.handleMethodCall(
        const DBusMethodCall(
          sender: ':1.1',
          interface: 'org.bluez.LEAdvertisement1',
          name: 'Release',
        ),
      ),
      isA<DBusMethodSuccessResponse>(),
    );
  });
}
