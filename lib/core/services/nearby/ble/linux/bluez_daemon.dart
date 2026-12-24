import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:submersion/core/services/nearby/ble/linux/bluez_gatt_objects.dart';

const _busName = 'org.bluez';
const _adapterInterface = 'org.bluez.Adapter1';
const _deviceInterface = 'org.bluez.Device1';
const _gattManagerInterface = 'org.bluez.GattManager1';
const _advertisingManagerInterface = 'org.bluez.LEAdvertisingManager1';
const _adapterInterfaces = [
  _adapterInterface,
  _gattManagerInterface,
  _advertisingManagerInterface,
];

/// A Bluetooth adapter, as it was when asked for.
class BluezAdapter {
  const BluezAdapter({
    required this.path,
    required this.powered,
    required this.canHost,
    required this.canAdvertise,
  });

  final DBusObjectPath path;
  final bool powered;

  /// It has a GATT server.
  final bool canHost;

  /// It has LE advertising.
  final bool canAdvertise;
}

sealed class BluezEvent {
  const BluezEvent();
}

class BluezPowerChanged extends BluezEvent {
  const BluezPowerChanged(this.powered);

  final bool powered;
}

class BluezDeviceConnection extends BluezEvent {
  const BluezDeviceConnection(this.deviceId, this.connected);

  final String deviceId;
  final bool connected;
}

/// The daemon dropped what it knew of a device. That ends its connection, but
/// most were only ever sighted: it forgets those half a minute later.
class BluezDeviceForgotten extends BluezEvent {
  const BluezDeviceForgotten(this.deviceId);

  final String deviceId;
}

/// The daemon or the adapter went away, and with it everything registered
/// and every connection.
class BluezLost extends BluezEvent {
  const BluezLost({this.byFailedCall = false});

  /// Given up here after a call went unanswered, rather than announced.
  final bool byFailedCall;
}

/// The daemon started, or an adapter or one of its abilities appeared: what
/// was not possible before may be now.
class BluezReturned extends BluezEvent {
  const BluezReturned();
}

/// The daemon answered, and the answer was no.
class BluezRefused implements Exception {
  const BluezRefused(this.errorName, this.message);

  final String errorName;
  final String message;

  @override
  String toString() =>
      'BlueZ refused: $errorName${message.isEmpty ? '' : ' ($message)'}';
}

/// Calls to BlueZ, the Linux Bluetooth daemon, and its signals.
///
/// The system bus is opened on the first call. A call that fails for any
/// reason but an answer from the daemon drops the connection, which makes
/// the daemon forget everything registered over it. If only the daemon was
/// silent, a new connection listens for its restart; otherwise the next call
/// opens one.
class BluezDaemon {
  BluezDaemon({
    DBusClient Function()? openBus,
    this.timeout = const Duration(seconds: 8),
  }) : _openBus = openBus ?? _systemBus;

  static DBusClient _systemBus() => DBusClient.system(introspectable: false);

  /// Errors that say the daemon or the adapter was not there to ask.
  static const _notRefusals = {
    'org.bluez.Error.NotReady',
    'org.freedesktop.DBus.Error.ServiceUnknown',
    'org.freedesktop.DBus.Error.NameHasNoOwner',
    'org.freedesktop.DBus.Error.NoReply',
    'org.freedesktop.DBus.Error.Timeout',
    'org.freedesktop.DBus.Error.TimedOut',
    'org.freedesktop.DBus.Error.Disconnected',
    'org.freedesktop.DBus.Error.UnknownObject',
  };

  /// Of those, the bus saying that the daemon does not run.
  static const _notRunning = {
    'org.freedesktop.DBus.Error.ServiceUnknown',
    'org.freedesktop.DBus.Error.NameHasNoOwner',
  };

  final DBusClient Function() _openBus;

  /// How long one call may take. The plugin gives a whole command 10 s.
  final Duration timeout;

  /// Synchronous, so a listener has dropped what was lost before the call
  /// that found out returns its error.
  final _events = StreamController<BluezEvent>.broadcast(sync: true);
  _Bus? _bus;

  /// The adapter in use.
  DBusObjectPath? _adapterPath;

  /// The daemon ran at some time since the app started.
  bool _wasRunning = false;
  bool _isStopped = false;

  Stream<BluezEvent> get events => _events.stream;

  /// The daemon was not running when last heard of. The bus starts it for
  /// any ordinary call, so whoever stopped it wants none.
  bool get isStopped => _isStopped;

  /// The adapter in use for as long as the daemon lists it, else the first
  /// one listed, or null without one. The plugin keeps to its first too,
  /// and the daemon lists an adapter plugged in later before the others.
  ///
  /// Starts a daemon that is not running, but only until it was seen to run.
  Future<BluezAdapter?> adapter() => _onBus((bus) async {
    final Map<DBusObjectPath, Map<String, Map<String, DBusValue>>> objects;
    try {
      objects = await bus.managedObjects(mayStart: !_wasRunning);
    } on DBusMethodResponseException catch (e) {
      if (_notRunning.contains(e.errorName)) _isStopped = true;
      rethrow;
    }
    _wasRunning = true;
    _isStopped = false;
    final adapters = {
      for (final MapEntry(key: path, value: interfaces) in objects.entries)
        if (interfaces[_adapterInterface] case final properties?)
          path: BluezAdapter(
            path: path,
            powered: _isTrue(properties['Powered']),
            canHost: interfaces.containsKey(_gattManagerInterface),
            canAdvertise: interfaces.containsKey(_advertisingManagerInterface),
          ),
    };
    final adapter = adapters[_adapterPath] ?? adapters.values.firstOrNull;
    _adapterPath = adapter?.path;
    return adapter;
  });

  /// Exports [app] and has the daemon host it. An application is registered
  /// at most once: the bus package keeps an object tied to its connection.
  Future<void> registerApplication(
    BluezAdapter adapter,
    BluezGattApplication app,
  ) => _register(
    adapter,
    app.objects,
    interface: _gattManagerInterface,
    method: 'RegisterApplication',
  );

  Future<void> unregisterApplication(
    BluezAdapter adapter,
    BluezGattApplication app,
  ) => _unregister(
    adapter,
    app.objects,
    interface: _gattManagerInterface,
    method: 'UnregisterApplication',
  );

  /// Exports [ad] and has the daemon advertise it; at most once per object.
  Future<void> registerAdvertisement(
    BluezAdapter adapter,
    BluezAdvertisementObject ad,
  ) => _register(
    adapter,
    [ad],
    interface: _advertisingManagerInterface,
    method: 'RegisterAdvertisement',
  );

  Future<void> unregisterAdvertisement(
    BluezAdapter adapter,
    BluezAdvertisementObject ad,
  ) => _unregister(
    adapter,
    [ad],
    interface: _advertisingManagerInterface,
    method: 'UnregisterAdvertisement',
  );

  Future<void> close() async {
    final bus = _bus;
    _bus = null;
    await bus?.close(timeout);
    await _events.close();
  }

  /// [objects] starts with the one the daemon is told about.
  Future<void> _register(
    BluezAdapter adapter,
    List<DBusObject> objects, {
    required String interface,
    required String method,
  }) async {
    try {
      await _onBus((bus) async {
        for (final object in objects) {
          await bus.client.registerObject(object);
        }
        await bus.client.callMethod(
          destination: _busName,
          path: adapter.path,
          interface: interface,
          name: method,
          values: [objects.first.path, DBusDict.stringVariant(const {})],
          replySignature: DBusSignature.empty,
          noAutoStart: true,
        );
      });
    } on DBusMethodResponseException catch (e) {
      if (e.errorName == 'org.bluez.Error.AlreadyExists') return;
      await _withdraw(objects);
      if (_notRefusals.contains(e.errorName)) rethrow;
      throw BluezRefused(e.errorName, _message(e.response));
    }
  }

  /// Never throws: whatever the daemon still holds goes with the
  /// connection.
  Future<void> _unregister(
    BluezAdapter adapter,
    List<DBusObject> objects, {
    required String interface,
    required String method,
  }) async {
    if (_bus == null) return;
    try {
      await _onBus(
        (bus) => bus.client.callMethod(
          destination: _busName,
          path: adapter.path,
          interface: interface,
          name: method,
          values: [objects.first.path],
          replySignature: DBusSignature.empty,
          noAutoStart: true,
        ),
      );
    } catch (_) {}
    await _withdraw(objects);
  }

  Future<void> _withdraw(List<DBusObject> objects) async {
    for (final object in objects.reversed) {
      if (_bus == null || !identical(object.client, _bus?.client)) return;
      try {
        await _onBus((bus) => bus.client.unregisterObject(object));
      } catch (_) {}
    }
  }

  /// Runs [call] within [timeout], opening the bus first if needed.
  Future<T> _onBus<T>(Future<T> Function(_Bus bus) call) async {
    final bus = _bus ??= _open();
    try {
      return await bus.ready.then((_) => call(bus)).timeout(timeout);
    } on DBusMethodResponseException {
      // An answer, so the connection works.
      rethrow;
    } catch (e) {
      if (identical(_bus, bus)) {
        _bus = e is TimeoutException && bus.isListening ? _open() : null;
        _onLost(byFailedCall: true);
        unawaited(bus.close(timeout));
      }
      rethrow;
    }
  }

  _Bus _open() => _Bus(
    _openBus(),
    onSignal: _onSignal,
    onDaemon: ({required lost, required returned}) {
      _isStopped = !returned;
      if (returned) _wasRunning = true;
      if (lost) _onLost();
      if (returned) _emit(const BluezReturned());
    },
  );

  void _onLost({bool byFailedCall = false}) {
    // After a failed call the adapter is still there, as far as is known.
    if (!byFailedCall) _adapterPath = null;
    _emit(BluezLost(byFailedCall: byFailedCall));
  }

  void _onSignal(DBusSignal signal) {
    switch (signal) {
      case DBusPropertiesChangedSignal(
            :final path,
            propertiesInterface: _adapterInterface,
            changedProperties: {'Powered': final powered},
          )
          // Before any adapter was asked for since the last loss, the one
          // that returned is not known yet.
          when path == (_adapterPath ?? path):
        _emit(BluezPowerChanged(_isTrue(powered)));
      case DBusPropertiesChangedSignal(
        :final path,
        propertiesInterface: _deviceInterface,
        changedProperties: {'Connected': final connected},
      ):
        _onDevice(path, (id) => BluezDeviceConnection(id, _isTrue(connected)));
      case DBusObjectManagerInterfacesAddedSignal(
            :final changedPath,
            interfacesAndProperties: {_deviceInterface: final device},
          )
          when _isTrue(device['Connected']):
        _onDevice(changedPath, (id) => BluezDeviceConnection(id, true));
      // The daemon may announce an adapter's abilities after the adapter.
      case DBusObjectManagerInterfacesAddedSignal(
            :final interfacesAndProperties,
          )
          when _adapterInterfaces.any(interfacesAndProperties.containsKey):
        _emit(const BluezReturned());
      case DBusObjectManagerInterfacesRemovedSignal(
        :final changedPath,
        :final interfaces,
      ):
        if (interfaces.contains(_deviceInterface)) {
          _onDevice(changedPath, BluezDeviceForgotten.new);
        } else if (changedPath == _adapterPath) {
          _onLost();
        }
    }
  }

  void _onDevice(DBusObjectPath path, BluezEvent Function(String id) event) {
    final adapter = _adapterPath;
    final id = bluezDeviceAddress(path);
    if (id == null || adapter == null || !path.isInNamespace(adapter)) return;
    _emit(event(id));
  }

  void _emit(BluezEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  static bool _isTrue(DBusValue? value) => value is DBusBoolean && value.value;

  static String _message(DBusMethodErrorResponse response) =>
      switch (response.values) {
        [DBusString(:final value), ...] => value,
        _ => '',
      };
}

/// One connection to the system bus, listening before anything is asked, so
/// no change falls between an answer and the first signal.
class _Bus {
  _Bus(
    this.client, {
    required void Function(DBusSignal signal) onSignal,
    required void Function({required bool lost, required bool returned})
    onDaemon,
  }) {
    // Connecting first: a stream listened to on a bus that is not there
    // fails where nothing can catch it.
    ready = client.ping().then((_) {
      if (_closed) return;
      _subscriptions
        ..add(objects.signals.listen(onSignal))
        ..add(
          client.nameOwnerChanged
              .where((e) => e.name == _busName)
              .listen(
                (e) => onDaemon(
                  lost: e.oldOwner != null,
                  returned: e.newOwner != null,
                ),
              ),
        );
      isListening = true;
    });
    // Reported by the calls that wait for it; there may be none.
    ready.ignore();
  }

  final DBusClient client;
  late final objects = DBusRemoteObjectManager(
    client,
    name: _busName,
    path: DBusObjectPath('/'),
  );
  late final Future<void> ready;

  /// Everything the daemon has. The bus package's own way to ask cannot
  /// leave a stopped daemon stopped.
  Future<Map<DBusObjectPath, Map<String, Map<String, DBusValue>>>>
  managedObjects({required bool mayStart}) async {
    final answer = await objects.callMethod(
      'org.freedesktop.DBus.ObjectManager',
      'GetManagedObjects',
      const [],
      replySignature: DBusSignature('a{oa{sa{sv}}}'),
      noAutoStart: !mayStart,
    );
    return {
      for (final MapEntry(key: path, value: interfaces)
          in answer.returnValues.single.asDict().entries)
        path.asObjectPath(): {
          for (final MapEntry(key: name, value: properties)
              in interfaces.asDict().entries)
            name.asString(): properties.asStringVariantDict(),
        },
    };
  }

  /// The bus itself answered, whatever the daemon does.
  bool isListening = false;
  final _subscriptions = <StreamSubscription<void>>[];
  bool _closed = false;

  /// Never throws, and gives up waiting for a bus that does not answer.
  Future<void> close(Duration timeout) async {
    _closed = true;
    final cancelled = [for (final s in _subscriptions) s.cancel()];
    try {
      await Future.wait(cancelled).timeout(timeout);
    } catch (_) {}
    try {
      await client.close().timeout(timeout);
    } catch (_) {}
  }
}
