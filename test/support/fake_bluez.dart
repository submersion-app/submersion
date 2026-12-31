import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';

const _gattManager = 'org.bluez.GattManager1';
const _advertisingManager = 'org.bluez.LEAdvertisingManager1';
const _service = 'org.bluez.GattService1';
const _characteristic = 'org.bluez.GattCharacteristic1';
const _failed = 'org.bluez.Error.Failed';

/// The BlueZ daemon on a private message bus in this process (issue #3732).
///
/// Real D-Bus traffic, so what is exported, what is called back and what a
/// lost connection withdraws are all checked. Calling back into the app
/// before a registration is answered is what the real daemon does, and
/// would deadlock an app that blocked on the answer.
class FakeBluez {
  FakeBluez._(
    this._address, {
    required bool powered,
    required this.gattManager,
    required this.advertisingManager,
  }) : _powered = powered;

  static const _adapterPath = '/org/bluez/hci0';
  static const _secondPath = '/org/bluez/hci1';

  static Future<FakeBluez> start({
    bool powered = true,
    bool gattManager = true,
    bool advertisingManager = true,
  }) async {
    final server = DBusServer();
    final address = await server.listenAddress(
      DBusAddress.unix(dir: Directory.systemTemp),
    );
    final fake = FakeBluez._(
      address,
      powered: powered,
      gattManager: gattManager,
      advertisingManager: advertisingManager,
    );
    addTearDown(() async {
      fake.activatable = false;
      await fake.stopDaemon();
      await server.close();
    });
    await fake.startDaemon();
    return fake;
  }

  final DBusAddress _address;
  final bool gattManager;
  final bool advertisingManager;

  /// Set to make the daemon refuse with this error name.
  String? refuseApplication;
  String? refuseAdvertisement;

  /// The daemon takes calls and never answers.
  bool silent = false;

  /// The bus starts a stopped daemon for a call that does not say otherwise,
  /// as systemd has it do on a real computer.
  bool activatable = false;

  /// Bluetooth is switched off while the next advertisement is asked for.
  bool powerOffAtNextAdvertisement = false;

  /// How often the app opened the bus.
  int opened = 0;

  /// How many of those connections got as far as hearing the daemon. What it
  /// does before that is never announced to them.
  int listening = 0;

  /// How often the app called the daemon, running or not.
  int asked = 0;
  int applicationRegistrations = 0;
  int advertisementRegistrations = 0;

  /// How often the app signalled a new value on a characteristic.
  int rings = 0;

  bool _powered;
  DBusClient? _daemon;
  _AdapterObject? _adapter;
  _AdapterObject? _secondAdapter;
  final _devices = <String, _DeviceObject>{};
  StreamSubscription<void>? _names;
  final _values = <StreamSubscription<void>>[];

  (String, DBusObjectPath)? _application;
  (String, DBusObjectPath)? _advertisement;
  Map<DBusObjectPath, Map<String, Map<String, DBusValue>>>? _tree;
  Map<String, DBusValue>? _onAir;

  /// The objects the app registered, or null.
  Map<DBusObjectPath, Map<String, Map<String, DBusValue>>>? get application =>
      _tree;

  /// The properties being advertised, or null when nothing is on the air.
  Map<String, DBusValue>? get advertisement => _onAir;

  int count(String interface) =>
      _tree?.values.where((object) => object.containsKey(interface)).length ??
      0;

  int get serviceCount => count(_service);
  int get characteristicCount => count(_characteristic);

  /// The app's connection to the bus. The package cannot look up the user
  /// id on macOS, and its server does not check the one it is given.
  DBusClient openBus() {
    opened++;
    return _AppBus(this);
  }

  DBusClient _client() => DBusClient(
    _address,
    introspectable: false,
    authClient: DBusAuthClient(uid: '0'),
  );

  bool get isRunning => _daemon != null;

  /// What the bus does for an ordinary call to the daemon, by this app or by
  /// the plugin.
  Future<void> activate() async {
    if (activatable && !isRunning) await startDaemon();
  }

  Future<void> startDaemon() async {
    final daemon = _daemon = _client();
    await daemon.registerObject(
      DBusObject(DBusObjectPath('/'), isObjectManager: true),
    );
    // The bus package lists objects in the order their paths were first
    // used, and the real daemon lists the newest adapter first.
    await daemon.registerObject(DBusObject(DBusObjectPath('$_secondPath/_')));
    await plugAdapter();
    await daemon.requestName('org.bluez');
    // A client that goes away takes what it registered with it.
    _names = daemon.nameOwnerChanged.listen((event) {
      if (event.newOwner != null) return;
      if (event.name == _application?.$1) _dropApplication();
      if (event.name == _advertisement?.$1) _dropAdvertisement();
    });
  }

  Future<void> stopDaemon() async {
    final daemon = _daemon;
    if (daemon == null) return;
    _daemon = null;
    _forget();
    _devices.clear();
    await _names?.cancel();
    // The bus only drops a client's names once it notices the closed socket,
    // and never answers a call it passed on before that: the app then waited
    // out its timeout instead of hearing that no daemon runs (issue #6279).
    await daemon.releaseName('org.bluez');
    await daemon.close();
  }

  Future<void> plugAdapter() async {
    final adapter = _adapter = _AdapterObject(
      this,
      path: _adapterPath,
      powered: _powered,
    );
    await _daemon!.registerObject(adapter);
  }

  /// Everything registered with the adapter goes with it.
  Future<void> unplugAdapter() async {
    for (final id in _devices.keys.toList()) {
      await removeDevice(id);
    }
    _forget();
    await _daemon!.unregisterObject(_adapter!);
  }

  /// Another adapter, which the daemon lists before the first.
  Future<void> plugSecondAdapter({bool powered = true}) async {
    final adapter = _secondAdapter = _AdapterObject(
      this,
      path: _secondPath,
      powered: powered,
    );
    await _daemon!.registerObject(adapter);
  }

  Future<void> setSecondPowered(bool powered) =>
      _secondAdapter!.setPowered(powered);

  /// Powering off takes the advertisement off the air but, like the real
  /// daemon, keeps its registration: asking again is `AlreadyExists` until
  /// the app withdraws it.
  Future<void> setPowered(bool powered) async {
    _powered = powered;
    if (!powered) _onAir = null;
    await _adapter!.setPowered(powered);
  }

  Future<void> connect(String id) async {
    final known = _devices[id];
    if (known != null) return known.setConnected(true);
    final device = _devices[id] = _DeviceObject(_devicePath(id));
    await _daemon!.registerObject(device);
  }

  Future<void> disconnect(String id) => _devices[id]!.setConnected(false);

  /// A scan came across a device that is not connected.
  Future<void> sight(String id) => _daemon!.registerObject(
    _devices[id] = _DeviceObject(_devicePath(id), connected: false),
  );

  Future<void> removeDevice(String id) =>
      _daemon!.unregisterObject(_devices.remove(id)!);

  Future<void> write(
    String id,
    String uuid,
    List<int> value, {
    int? mtu,
    int? offset,
  }) => _call(uuid, 'WriteValue', [
    DBusArray.byte(value),
    _options(id, mtu, offset),
  ]);

  Future<Uint8List> read(
    String id,
    String uuid, {
    int? mtu,
    int? offset,
  }) async {
    final response = await _call(uuid, 'ReadValue', [
      _options(id, mtu, offset),
    ]);
    return Uint8List.fromList(
      response.returnValues.single.asByteArray().toList(),
    );
  }

  Future<void> startNotify(String uuid) => _call(uuid, 'StartNotify', const []);

  Future<DBusMethodSuccessResponse> _call(
    String uuid,
    String method,
    List<DBusValue> values,
  ) {
    final path = _tree!.entries
        .firstWhere(
          (e) => e.value[_characteristic]?['UUID'] == DBusString(uuid),
        )
        .key;
    return _daemon!.callMethod(
      destination: _application!.$1,
      path: path,
      interface: _characteristic,
      name: method,
      values: values,
    );
  }

  static DBusObjectPath _devicePath(String id) => DBusObjectPath(
    '$_adapterPath/dev_${id.toUpperCase().replaceAll(':', '_')}',
  );

  static DBusValue _options(String id, int? mtu, int? offset) =>
      DBusDict.stringVariant({
        'device': _devicePath(id),
        'link': const DBusString('LE'),
        if (mtu != null) 'mtu': DBusUint16(mtu),
        if (offset != null) 'offset': DBusUint16(offset),
      });

  void _forget() {
    _dropApplication();
    _dropAdvertisement();
  }

  void _dropApplication() {
    _application = null;
    _tree = null;
    for (final values in _values) {
      unawaited(values.cancel());
    }
    _values.clear();
  }

  void _dropAdvertisement() {
    _advertisement = null;
    _onAir = null;
  }

  Future<DBusMethodResponse> _handle(DBusMethodCall call) async {
    if (silent) return Completer<DBusMethodResponse>().future;
    final path = call.values.first.asObjectPath();
    final key = (call.sender!, path);
    switch ((call.interface, call.name)) {
      case (_gattManager, 'RegisterApplication') when gattManager:
        if (refuseApplication case final error?) {
          return DBusMethodErrorResponse(error);
        }
        if (_application == key) return _alreadyExists();
        applicationRegistrations++;
        final tree = await DBusRemoteObjectManager(
          _daemon!,
          name: call.sender!,
          path: path,
        ).getManagedObjects();
        _application = key;
        _tree = tree;
        for (final MapEntry(key: object, value: interfaces) in tree.entries) {
          if (!interfaces.containsKey(_characteristic)) continue;
          _values.add(
            DBusRemoteObject(_daemon!, name: call.sender!, path: object)
                .propertiesChanged
                .where((s) => s.changedProperties.containsKey('Value'))
                .listen((_) => rings++),
          );
        }
        return DBusMethodSuccessResponse();
      case (_gattManager, 'UnregisterApplication') when gattManager:
        if (_application != key) return _doesNotExist();
        _dropApplication();
        return DBusMethodSuccessResponse();
      case (_advertisingManager, 'RegisterAdvertisement')
          when advertisingManager:
        if (refuseAdvertisement case final error?) {
          return DBusMethodErrorResponse(error);
        }
        if (powerOffAtNextAdvertisement) await setPowered(false);
        if (!_powered) return DBusMethodErrorResponse(_failed);
        if (_advertisement == key) return _alreadyExists();
        advertisementRegistrations++;
        final properties = await DBusRemoteObject(
          _daemon!,
          name: call.sender!,
          path: path,
        ).getAllProperties('org.bluez.LEAdvertisement1');
        _advertisement = key;
        _onAir = properties;
        return DBusMethodSuccessResponse();
      case (_advertisingManager, 'UnregisterAdvertisement')
          when advertisingManager:
        if (_advertisement != key) return _doesNotExist();
        _dropAdvertisement();
        return DBusMethodSuccessResponse();
      default:
        return DBusMethodErrorResponse.unknownMethod();
    }
  }

  static DBusMethodResponse _alreadyExists() =>
      DBusMethodErrorResponse('org.bluez.Error.AlreadyExists');

  static DBusMethodResponse _doesNotExist() =>
      DBusMethodErrorResponse('org.bluez.Error.DoesNotExist');
}

/// The app's side of the bus.
class _AppBus extends DBusClient {
  _AppBus(this._fake)
    : super(
        _fake._address,
        introspectable: false,
        authClient: DBusAuthClient(uid: '0'),
      );

  final FakeBluez _fake;

  @override
  Future<DBusMethodSuccessResponse> callMethod({
    String? destination,
    required DBusObjectPath path,
    String? interface,
    required String name,
    Iterable<DBusValue> values = const [],
    DBusSignature? replySignature,
    bool noReplyExpected = false,
    bool noAutoStart = false,
    bool allowInteractiveAuthorization = false,
  }) async {
    if (destination == 'org.bluez') {
      _fake.asked++;
      if (!noAutoStart) await _fake.activate();
    }
    final answer = await super.callMethod(
      destination: destination,
      path: path,
      interface: interface,
      name: name,
      values: values,
      replySignature: replySignature,
      noReplyExpected: noReplyExpected,
      noAutoStart: noAutoStart,
      allowInteractiveAuthorization: allowInteractiveAuthorization,
    );
    if (name == 'AddMatch' &&
        values.single.asString().contains("sender='org.bluez'")) {
      _fake.listening++;
    }
    return answer;
  }
}

class _AdapterObject extends DBusObject {
  _AdapterObject(this._fake, {required String path, required bool powered})
    : _powered = powered,
      super(DBusObjectPath(path));

  final FakeBluez _fake;
  bool _powered;

  Future<void> setPowered(bool powered) {
    _powered = powered;
    return emitPropertiesChanged(
      'org.bluez.Adapter1',
      changedProperties: {'Powered': DBusBoolean(powered)},
    );
  }

  @override
  Map<String, Map<String, DBusValue>> get interfacesAndProperties => {
    'org.bluez.Adapter1': {'Powered': DBusBoolean(_powered)},
    if (_fake.gattManager) _gattManager: const {},
    if (_fake.advertisingManager) _advertisingManager: const {},
  };

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall methodCall) =>
      _fake._handle(methodCall);
}

class _DeviceObject extends DBusObject {
  _DeviceObject(super.path, {bool connected = true}) : _connected = connected;

  bool _connected;

  @override
  Map<String, Map<String, DBusValue>> get interfacesAndProperties => {
    'org.bluez.Device1': {'Connected': DBusBoolean(_connected)},
  };

  Future<void> setConnected(bool connected) {
    _connected = connected;
    return emitPropertiesChanged(
      'org.bluez.Device1',
      changedProperties: {'Connected': DBusBoolean(connected)},
    );
  }
}
