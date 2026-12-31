import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/nearby/ble/ble_nearby_carrier.dart';
import 'package:submersion/core/services/nearby/ble/linux/bluez_daemon.dart';
import 'package:submersion/core/services/nearby/ble/linux/bluez_peripheral_install_io.dart';
import 'package:submersion/core/services/nearby/ble/linux/bluez_peripheral_platform.dart';
import 'package:submersion/core/services/nearby/ble/nearby_gatt.dart';
import 'package:submersion/core/services/nearby/nearby_link_manager.dart';
import 'package:submersion/core/services/nearby/nearby_peer_store.dart';
import 'package:submersion/core/services/sync/changeset_log/peer_cursor_store.dart';
import 'package:universal_ble/universal_ble.dart';

import '../../../../../helpers/wait_until.dart';
import '../../../../../support/fake_ble_radio.dart';
import '../../../../../support/fake_bluez.dart';
import '../../../../../support/fake_nearby_sync_engine.dart';
import '../../../../../support/memory_nearby_secrets.dart';
import '../../../../../support/nearby_link_harness.dart';

/// The plugin's scanning half after the daemon restarted: it watches the
/// adapter it found first, so it neither changes its answer nor reports
/// anything again.
class _StaleCentral extends FakeAppleCentral {
  _StaleCentral(this._fake) : super(serviceUuid: nearbyServiceUuid);

  final FakeBluez _fake;
  bool _scanning = false;

  @override
  Future<AvailabilityState> getBluetoothAvailabilityState() async =>
      AvailabilityState.poweredOff;

  @override
  Future<void> startScan({
    ScanFilter? scanFilter,
    PlatformConfig? platformConfig,
  }) async => _scanning = true;

  /// An ordinary call to the daemon, made for as long as the plugin has not
  /// heard that the scan ended, and it hears nothing from a daemon that died.
  @override
  Future<void> stopScan() async {
    if (_scanning) await _fake.activate();
  }
}

/// Bluetooth going away and coming back while the app stays open, through
/// the link manager as in the app: nothing here asks it to advertise again.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeBluez fake;

  setUp(() async => fake = await FakeBluez.start());

  /// An open app on the pairing page, once it is being advertised.
  Future<NearbyLinkManager> openApp({
    Duration timeout = const Duration(seconds: 8),
    FakeAppleCentral? central,
  }) async {
    final platform = BluezPeripheralPlatform(
      daemon: BluezDaemon(openBus: fake.openBus, timeout: timeout),
    );
    UniversalBlePeripheral.setInstance(platform);
    addTearDown(
      () => UniversalBlePeripheral.setInstance(
        UniversalBlePeripheralUnsupported(),
      ),
    );
    useFakeBleRadio(central: central ?? _StaleCentral(fake));

    final bluetooth = linuxBluetooth(platform);
    final carrier = BleNearbyCarrier(
      canAdvertise: true,
      needsPermission: false,
      sharedConnection: true,
      readAvailability: bluetooth.readAvailability,
      availabilityUpdates: bluetooth.availabilityUpdates,
      startScan: bluetooth.startScan,
      stopScan: bluetooth.stopScan,
    );
    addTearDown(carrier.dispose);

    final db = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);
    final temp = Directory.systemTemp.createTempSync('bluez_recovery');
    addTearDown(() => temp.deleteSync(recursive: true));
    final manager = NearbyLinkManager(
      carrier: carrier,
      engine: FakeNearbySyncEngine(
        self: nearbyTestIdentity('L'),
        marks: {'L': fakeHlc(5, 'L')},
        tempDir: temp,
      ),
      secrets: MemoryNearbySecrets(),
      peers: NearbyPeerStore(db),
      cursors: PeerCursorStore(db),
      autoSyncEnabled: () => true,
      tempDir: () async => temp,
    );
    addTearDown(manager.dispose);
    await manager.setForeground(true);
    await manager.enterPairingMode();
    expect(fake.advertisement, isNotNull);
    return manager;
  }

  /// Runs [change] and returns once the app has dealt with it, which takes it
  /// at least [calls] to the daemon.
  Future<void> settled(
    NearbyLinkManager manager,
    Future<void> Function() change, {
    required int calls,
  }) async {
    final before = fake.asked;
    await change();
    await waitUntil(() async => fake.asked >= before + calls);
    await manager.refresh();
  }

  Future<void> isFoundAgain() async {
    await waitUntil(() async => fake.advertisement != null);
    expect(fake.characteristicCount, 3);
  }

  test('after the daemon restarted', () async {
    await openApp();
    await fake.stopDaemon();
    await fake.startDaemon();
    await isFoundAgain();
  });

  test('after the daemon switched the adapter off, restarted, and switched it '
      'on once running', () async {
    await openApp();
    await fake.setPowered(false);
    await fake.stopDaemon();
    await fake.startDaemon();
    await fake.setPowered(true);
    await isFoundAgain();
  });

  test('after the adapter was unplugged and one plugged in', () async {
    await openApp();
    await fake.unplugAdapter();
    await fake.plugAdapter();
    await isFoundAgain();
  });

  test('after the adapter came back switched off, and was switched on '
      'later', () async {
    await openApp();
    await fake.setPowered(false);
    await fake.unplugAdapter();
    await fake.plugAdapter();
    await pumpEventQueue();
    expect(fake.advertisement, isNull);
    await fake.setPowered(true);
    await isFoundAgain();
  });

  test('after Bluetooth was switched off and on with a second adapter '
      'plugged in, which changes nothing by itself', () async {
    final manager = await openApp();
    await settled(
      manager,
      () => fake.plugSecondAdapter(powered: false),
      calls: 2,
    );
    expect(fake.advertisement, isNotNull);

    await settled(manager, () => fake.setPowered(false), calls: 1);
    expect(fake.advertisement, isNull);
    await fake.setPowered(true);
    await isFoundAgain();
  });

  test('after the daemon was stopped and started by someone else: this app '
      'leaves it stopped', () async {
    final manager = await openApp();
    fake.activatable = true;
    await settled(manager, fake.stopDaemon, calls: 1);
    expect(fake.isRunning, isFalse);

    await fake.startDaemon();
    await isFoundAgain();
  });

  test('after a daemon that no longer answered was restarted', () async {
    await openApp(timeout: const Duration(seconds: 1));
    fake.silent = true;
    // Asked for something it does not answer, the connection is dropped.
    await UniversalBlePeripheral.stopAdvertising();
    expect(fake.opened, 2);
    // Nothing waits for the new connection, and a restart it is too late to
    // hear is never announced again.
    await waitUntil(() async => fake.listening == 2);

    await fake.stopDaemon();
    fake.silent = false;
    await fake.startDaemon();
    await isFoundAgain();
  });

  test('after the adapter was replaced, on a computer where the plugin could '
      'not start its scanner', () async {
    final scanner = FailedLinuxScanner(serviceUuid: nearbyServiceUuid);
    await openApp(central: scanner);
    await fake.unplugAdapter();
    await fake.plugAdapter();
    await isFoundAgain();
    expect(scanner.calls, 1, reason: 'it answers nobody after that');
  });
}
