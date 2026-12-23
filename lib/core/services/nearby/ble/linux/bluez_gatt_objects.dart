import 'dart:typed_data';

import 'package:dbus/dbus.dart';
import 'package:universal_ble/universal_ble.dart';
// The type addService hands a platform backend; the plugin exports the
// backend interface but not this.
// ignore: implementation_imports
import 'package:universal_ble/src/universal_ble.g.dart'
    show PeripheralCharacteristic, PeripheralService;

/// The objects this app exports on the system bus for BlueZ, the Linux
/// Bluetooth daemon, to call (issue #3732). Nothing here calls the daemon.

const _serviceInterface = 'org.bluez.GattService1';
const _characteristicInterface = 'org.bluez.GattCharacteristic1';
const _advertisementInterface = 'org.bluez.LEAdvertisement1';

final _devicePath = RegExp(r'/dev((?:_[0-9A-Fa-f]{2}){6})$');

/// The lower-case Bluetooth address of a BlueZ device object, the form the
/// plugin's scanner reports, or null for any other object.
String? bluezDeviceAddress(DBusObjectPath path) => _devicePath
    .firstMatch(path.value)
    ?.group(1)
    ?.substring(1)
    .replaceAll('_', ':')
    .toLowerCase();

/// One read or write from a connected device.
class BluezRequest {
  const BluezRequest({required this.deviceId, this.mtu, this.offset = 0});

  final String deviceId;

  /// The connection's ATT MTU; null from a BlueZ too old to say.
  final int? mtu;
  final int offset;
}

/// Answers the daemon's calls. Null and false refuse a request.
abstract interface class BluezGattHandler {
  Uint8List? onRead(String characteristicUuid, BluezRequest request);

  bool onWrite(
    String characteristicUuid,
    Uint8List value,
    BluezRequest request,
  );

  /// Some device subscribed; BlueZ does not say which.
  void onStartNotify(String characteristicUuid);
}

/// A GATT service as the tree of objects `RegisterApplication` reads.
class BluezGattApplication {
  BluezGattApplication(PeripheralService service, BluezGattHandler handler)
    : root = DBusObject(DBusObjectPath(_rootPath), isObjectManager: true) {
    final serviceObject = _ServiceObject(
      DBusObjectPath('$_rootPath/service0'),
      service,
    );
    objects = List.unmodifiable([
      root,
      serviceObject,
      for (final (index, characteristic) in service.characteristics.indexed)
        BluezCharacteristicObject(
          DBusObjectPath('${serviceObject.path.value}/char$index'),
          servicePath: serviceObject.path,
          characteristic: characteristic,
          handler: handler,
        ),
    ]);
  }

  static const _rootPath = '/app/submersion/nearby';

  final DBusObject root;

  /// The root, then the service, then its characteristics: a parent is
  /// always exported before its children.
  late final List<DBusObject> objects;

  BluezCharacteristicObject? characteristic(String uuid) => objects
      .whereType<BluezCharacteristicObject>()
      .where((object) => object.uuid == uuid)
      .firstOrNull;
}

class _ServiceObject extends DBusObject {
  _ServiceObject(super.path, this._service);

  final PeripheralService _service;

  @override
  Map<String, Map<String, DBusValue>> get interfacesAndProperties => {
    _serviceInterface: {
      'UUID': DBusString(_service.uuid),
      'Primary': DBusBoolean(_service.primary),
    },
  };

  @override
  Future<DBusMethodResponse> getAllProperties(String interface) async =>
      DBusGetAllPropertiesResponse(
        interfacesAndProperties[interface] ?? const {},
      );
}

class BluezCharacteristicObject extends DBusObject {
  BluezCharacteristicObject(
    super.path, {
    required DBusObjectPath servicePath,
    required PeripheralCharacteristic characteristic,
    required BluezGattHandler handler,
  }) : uuid = characteristic.uuid,
       _servicePath = servicePath,
       _flags = [for (final p in characteristic.properties) ?_flag(p)],
       _handler = handler;

  final String uuid;
  final DBusObjectPath _servicePath;
  final List<String> _flags;
  final BluezGattHandler _handler;

  static String? _flag(CharacteristicProperty property) => switch (property) {
    CharacteristicProperty.read => 'read',
    CharacteristicProperty.write => 'write',
    CharacteristicProperty.writeWithoutResponse => 'write-without-response',
    CharacteristicProperty.notify => 'notify',
    CharacteristicProperty.indicate => 'indicate',
    _ => null,
  };

  @override
  Map<String, Map<String, DBusValue>> get interfacesAndProperties => {
    _characteristicInterface: {
      'UUID': DBusString(uuid),
      'Service': _servicePath,
      'Flags': DBusArray.string(_flags),
    },
  };

  @override
  Future<DBusMethodResponse> getAllProperties(String interface) async =>
      DBusGetAllPropertiesResponse(
        interfacesAndProperties[interface] ?? const {},
      );

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall methodCall) async {
    if (methodCall.interface != _characteristicInterface) {
      return DBusMethodErrorResponse.unknownInterface();
    }
    // BlueZ sends a device's first write right behind its subscription, and
    // both can come out of one read of the socket. The subscription is
    // passed on through a stream, which takes a turn to deliver; every
    // request takes one too, or that write would overtake it.
    if (methodCall.name != 'StartNotify') await null;
    final values = methodCall.values;
    switch ((methodCall.name, methodCall.signature.value)) {
      case ('ReadValue', 'a{sv}'):
        final request = _request(values[0]);
        final answer = request == null ? null : _handler.onRead(uuid, request);
        return answer == null
            ? _failed()
            : DBusMethodSuccessResponse([DBusArray.byte(answer)]);
      case ('WriteValue', 'aya{sv}'):
        final request = _request(values[1]);
        if (request == null) return _failed();
        if (request.offset > 0) {
          return DBusMethodErrorResponse('org.bluez.Error.InvalidOffset');
        }
        final value = Uint8List.fromList(values[0].asByteArray().toList());
        return _handler.onWrite(uuid, value, request)
            ? DBusMethodSuccessResponse()
            : _failed();
      case ('StartNotify', ''):
        _handler.onStartNotify(uuid);
        return DBusMethodSuccessResponse();
      case ('StopNotify', ''):
        return DBusMethodSuccessResponse();
      default:
        return DBusMethodErrorResponse.unknownMethod();
    }
  }

  static DBusMethodErrorResponse _failed() =>
      DBusMethodErrorResponse('org.bluez.Error.Failed');

  static BluezRequest? _request(DBusValue value) {
    final options = value.asStringVariantDict();
    final device = options['device'];
    final deviceId = device is DBusObjectPath
        ? bluezDeviceAddress(device)
        : null;
    if (deviceId == null) return null;
    int? number(String name) => switch (options[name]) {
      DBusUint16(:final value) => value,
      _ => null,
    };
    return BluezRequest(
      deviceId: deviceId,
      mtu: number('mtu'),
      offset: number('offset') ?? 0,
    );
  }

  /// Sends [value] to every subscribed device: BlueZ forwards a change of
  /// the characteristic's value as a notification.
  Future<void> notify(Uint8List value) => emitPropertiesChanged(
    _characteristicInterface,
    changedProperties: {'Value': DBusArray.byte(value)},
  );
}

/// The advertisement: the service and nothing about who is advertising.
class BluezAdvertisementObject extends DBusObject {
  BluezAdvertisementObject({required List<String> serviceUuids})
    : _properties = {
        'Type': const DBusString('peripheral'),
        'ServiceUUIDs': DBusArray.string(serviceUuids),
        // By default a scanning BlueZ ignores a new device whose
        // advertisement is not marked discoverable, so without this two
        // Linux computers never see each other.
        'Discoverable': const DBusBoolean(true),
      },
      super(DBusObjectPath('/app/submersion/advertisement'));

  final Map<String, DBusValue> _properties;

  @override
  Map<String, Map<String, DBusValue>> get interfacesAndProperties => {
    _advertisementInterface: _properties,
  };

  @override
  Future<DBusMethodResponse> getProperty(String interface, String name) async {
    final value = interface == _advertisementInterface
        ? _properties[name]
        : null;
    return value == null
        ? DBusMethodErrorResponse.unknownProperty()
        : DBusGetPropertyResponse(value);
  }

  @override
  Future<DBusMethodResponse> getAllProperties(String interface) async =>
      DBusGetAllPropertiesResponse(
        interface == _advertisementInterface ? _properties : const {},
      );

  /// BlueZ calls `Release` as it drops the advertisement on its own; the
  /// power and daemon events already say so.
  @override
  Future<DBusMethodResponse> handleMethodCall(
    DBusMethodCall methodCall,
  ) async =>
      methodCall.interface == _advertisementInterface &&
          methodCall.name == 'Release'
      ? DBusMethodSuccessResponse()
      : DBusMethodErrorResponse.unknownMethod();
}
