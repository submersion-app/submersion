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
  _StaleCentral() : super(serviceUuid: nearbyServiceUuid);

  @override
  Future<AvailabilityState> getBluetoothAvailabilityState() async =>
      AvailabilityState.poweredOff;

  @override
  Future<void> startScan({
    ScanFilter? scanFilter,
    PlatformConfig? platformConfig,
  }) async {}

  @override
  Future<void> stopScan() async {}
}

/// Bluetooth going away and coming back while the app stays open, through
/// the link manager as in the app: nothing here asks it to advertise again.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeBluez fake;

  setUp(() async => fake = await FakeBluez.start());

  /// An open app on the pairing page, once it is being advertised.
  Future<void> openApp({Duration timeout = const Duration(seconds: 8)}) async {
    final platform = BluezPeripheralPlatform(
      daemon: BluezDaemon(openBus: fake.openBus, timeout: timeout),
    );
    UniversalBlePeripheral.setInstance(platform);
    addTearDown(
      () => UniversalBlePeripheral.setInstance(
        UniversalBlePeripheralUnsupported(),
      ),
    );
    useFakeBleRadio(central: _StaleCentral());

    final bluetooth = bluezAvailability(platform);
    final carrier = BleNearbyCarrier(
      canAdvertise: true,
      needsPermission: false,
      sharedConnection: true,
      readAvailability: bluetooth.read,
      availabilityUpdates: bluetooth.updates,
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

  test('after a daemon that no longer answered was restarted', () async {
    await openApp(timeout: const Duration(seconds: 1));
    fake.silent = true;
    // Asked for something it does not answer, the connection is dropped.
    await UniversalBlePeripheral.stopAdvertising();
    expect(fake.opened, 2, reason: 'listening again');

    await fake.stopDaemon();
    fake.silent = false;
    await fake.startDaemon();
    await isFoundAgain();
  });
}
