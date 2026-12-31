# Nearby Sync: Advertise on Linux Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let a Linux computer host and advertise the Submersion nearby service, so two Linux computers can pair and sync.

**Architecture:** A `UniversalBlePeripheralPlatform` built on BlueZ's D-Bus interface is installed into `universal_ble` on Linux, so `BleNearbyCarrier` reuses its whole peripheral half. The carrier gains a Linux-only mode for two links sharing one Bluetooth connection, and reports whether other devices can find this one. Settings shows the note from that report.

**Tech Stack:** Flutter, Riverpod, `universal_ble` 3.1.0, `dbus` 0.7.13 (client, exported objects, and its server as a private test bus).

**Spec:** `docs/design/specs/2026-12-22-nearby-advertise-on-linux-design.md`

## Global Constraints

- `dbus: ^0.7.13` becomes a direct dependency. No other version in `pubspec.lock` changes. `bluez` is not imported.
- Files that import `dbus` are reached from the app only through a conditional import (`if (dart.library.js_interop)`), as `lib/core/platform/host_platform.dart` does.
- The system bus is opened on first hosting, never at launch or in a constructor.
- Android, Apple platforms and Windows keep today's behaviour: every new carrier rule is behind `sharedConnection`, false by default.
- Device ids are lower-case addresses (`aa:bb:cc:dd:ee:ff`) everywhere above the D-Bus objects.
- Layers above the carrier (`nearby_link_manager.dart`, sessions, sync) do not change.
- The note, English: `This computer's Bluetooth can't be found by other devices, so it syncs with any nearby device except another computer like it`. Translated in all 11 ARB files.
- Files stay under 800 lines. No em-dashes, emojis or AI-tool names.
- Local tests: only the files named in each task, by path. Before each commit: `dart format .` and `flutter analyze`.

## Review Focus

1. The other device walks out of range mid-sync: its link closes and this computer advertises again. Task 3 (disconnect event), Task 5 (advertising returns).
2. The daemon accepts a call and never answers: starting ends in an error within 8 seconds, shows no note, and the next refresh works. Task 3.
3. The app leaves the foreground while a link is open: advertising does not come back when that link closes. Task 5.
4. A dial that fails: advertising returns, and a session the other device holds open survives. Task 5.
5. A USB Bluetooth adapter is unplugged and plugged back in: the next start hosts the service again instead of believing it still does. Task 3.

---

## File structure

Under `lib/core/services/nearby/`:

| File | Responsibility |
| --- | --- |
| `ble/linux/bluez_gatt_objects.dart` (new) | The exported objects: root, service, characteristics, advertisement. No calls to the daemon |
| `ble/linux/bluez_daemon.dart` (new) | Calls to and signals from the daemon: adapter, register, unregister, connections, loss |
| `ble/linux/bluez_peripheral_platform.dart` (new) | `UniversalBlePeripheralPlatform` over the two files above |
| `ble/linux/bluez_peripheral_install.dart`, `_io.dart`, `_web.dart` (new) | Installs it once on Linux; the web stub does nothing |
| `ble/ble_link_ledger.dart` (new) | Which links are open per device, and which disconnects are held back |
| `ble/ble_nearby_carrier.dart` (modify) | `sharedConnection` rules, `isFindable` |
| `nearby_carrier.dart` (modify) | `isFindable`, `findableChanges`, `NearbyNotFindable` |

Tests: `test/support/fake_bluez.dart` (new), and one test file per new source file under `test/core/services/nearby/ble/`.

---

### Task 1: The exported objects

**Files:**
- Create: `lib/core/services/nearby/ble/linux/bluez_gatt_objects.dart`
- Modify: `pubspec.yaml` (add `dbus: ^0.7.13`; correct the `universal_ble` comment, which says Linux cannot advertise)
- Test: `test/core/services/nearby/ble/linux/bluez_gatt_objects_test.dart`

**Interfaces:**
- Produces:
  - `String? bluezDeviceAddress(DBusObjectPath path)`
  - `class BluezRequest { final String deviceId; final int? mtu; final int offset; }`
  - `abstract interface class BluezGattHandler { Uint8List? onRead(String characteristicUuid, BluezRequest request); bool onWrite(String characteristicUuid, Uint8List value, BluezRequest request); void onStartNotify(String characteristicUuid); }` (null and false mean refused)
  - `class BluezGattApplication { BluezGattApplication(PeripheralService service, BluezGattHandler handler); DBusObject get root; List<DBusObject> get objects; BluezCharacteristicObject? characteristic(String uuid); }`, where `objects` is root first, then the service, then its characteristics
  - `class BluezCharacteristicObject extends DBusObject { Future<void> notify(Uint8List value); }`
  - `class BluezAdvertisementObject extends DBusObject { BluezAdvertisementObject({required List<String> serviceUuids}); }`

- [ ] **Step 1: Write the failing tests**, calling `handleMethodCall` and `interfacesAndProperties` directly, with no bus:

| Test | Asserts |
| --- | --- |
| a device path gives the address the scanner reports | `/org/bluez/hci0/dev_AA_BB_CC_DD_EE_FF` gives `aa:bb:cc:dd:ee:ff`; `/org/bluez/hci0` gives null |
| the tree is what RegisterApplication reads | root `isObjectManager`; service has `UUID`, `Primary` true; each characteristic has `UUID`, `Service` (the service's path) and `Flags` |
| flags | inbox `['write', 'write-without-response']`, outbox `['read']`, doorbell `['notify']` |
| the advertisement | `Type` `peripheral`, `ServiceUUIDs` the one given, `Discoverable` true; no `LocalName` key |
| a read passes device, MTU and offset | options `{device, mtu: 247, offset: 5}` reach the handler as `BluezRequest('aa:bb:cc:dd:ee:ff', 247, 5)`; the answer is the handler's bytes |
| a write passes its value; an offset above 0 is refused | handler called once; `org.bluez.Error.InvalidOffset`, handler not called |
| a refused request | `org.bluez.Error.Failed` |
| a request with no device | `org.bluez.Error.Failed`, handler not called |

- [ ] **Step 2: Run, expect a compile failure.** `flutter test test/core/services/nearby/ble/linux/bluez_gatt_objects_test.dart`
- [ ] **Step 3: Implement.** Paths: root `/app/submersion/nearby`, service `/service0`, characteristics `/char0` onward beneath it, advertisement `/app/submersion/advertisement`. `PeripheralService` comes from `package:universal_ble/src/universal_ble.g.dart` with `// ignore: implementation_imports` and the reason. `notify` is `emitPropertiesChanged('org.bluez.GattCharacteristic1', changedProperties: {'Value': ...})`. `BluezAdvertisementObject` answers `getAllProperties`, `getProperty` and `Release`.
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(nearby): BlueZ GATT and advertisement objects`

### Task 2: The daemon, and a fake of it

**Files:**
- Create: `lib/core/services/nearby/ble/linux/bluez_daemon.dart`, `test/support/fake_bluez.dart`
- Test: `test/core/services/nearby/ble/linux/bluez_daemon_test.dart`

**Interfaces:**
- Consumes: Task 1's objects.
- Produces:
  - `class BluezAdapter { final DBusObjectPath path; final bool powered; final bool canHost; final bool canAdvertise; }` (`canHost`: has `GattManager1`; `canAdvertise`: has `LEAdvertisingManager1`)
  - `sealed class BluezEvent`; `BluezPowerChanged(bool powered)`, `BluezDeviceConnection(String deviceId, bool connected)`, `BluezLost()`
  - `class BluezDaemon { BluezDaemon({DBusClient Function()? openBus, Duration timeout = const Duration(seconds: 8)}); Stream<BluezEvent> get events; Future<BluezAdapter?> adapter(); Future<void> registerApplication(BluezAdapter a, BluezGattApplication app); Future<void> unregisterApplication(BluezAdapter a, BluezGattApplication app); Future<void> registerAdvertisement(BluezAdapter a, BluezAdvertisementObject ad); Future<void> unregisterAdvertisement(BluezAdapter a, BluezAdvertisementObject ad); Future<void> close(); }`
  - `class BluezRefused implements Exception { final String errorName; final String message; }`
  - `class FakeBluez { static Future<FakeBluez> start({bool powered = true, bool gattManager = true, bool advertisingManager = true}); DBusClient openBus(); ... }` with `application` (the tree the app registered, or null), `advertisement` (its properties, or null), `refuseApplication` / `refuseAdvertisement` (`String?` error names), `silent` (accepts calls, never answers), `setPowered(bool)`, `connect(id)`, `disconnect(id)`, `removeDevice(id)`, `write(id, uuid, bytes, {mtu, offset})`, `read(id, uuid, {mtu, offset})`, `startNotify(uuid)`, `rings` (count of `Value` signals), `unplugAdapter()`, `plugAdapter()`, `stopDaemon()`, `startDaemon()`

- [ ] **Step 1: Write `FakeBluez`.** A `DBusServer` on `DBusAddress.unix(dir: Directory.systemTemp)`; the fake daemon is a client that owns `org.bluez`. Every client uses `DBusAuthClient(uid: '0')`: the package cannot look up the user id on macOS, and its server does not check it. `RegisterApplication` calls `GetManagedObjects` on the caller before replying, and `RegisterAdvertisement` calls `GetAll`, as the real daemon does, so a deadlock would show. Everything closes in `addTearDown`.
- [ ] **Step 2: Write the failing tests:**

| Test | Asserts |
| --- | --- |
| the first adapter, with what it can do | `powered`, `canHost`, `canAdvertise` match the fake's settings |
| no adapter | `adapter()` is null |
| registering hands the daemon the whole tree | `fake.application` has 1 service and 3 characteristics |
| registering twice is not an error | `org.bluez.Error.AlreadyExists` is success |
| a refusal | `org.bluez.Error.NotPermitted` and `org.freedesktop.DBus.Error.AccessDenied` throw `BluezRefused` with that `errorName` |
| no daemon, and a silent daemon | neither throws `BluezRefused`; the silent one ends in `TimeoutException` within `timeout` (test uses 50 ms) |
| events | power off and on, a device's `Connected` both ways, `removeDevice` as disconnected, `stopDaemon` and `unplugAdapter` as `BluezLost` |

- [ ] **Step 3: Run, expect a compile failure. Step 4: Implement.** `openBus` defaults to `DBusClient.system(introspectable: false)`, called on first use. Adapter and devices come from `DBusRemoteObjectManager(name: 'org.bluez', path: '/')`; loss of the daemon from `nameOwnerChanged`. `BluezRefused` is any `DBusMethodResponseException` other than `AlreadyExists`, `org.bluez.Error.NotReady`, and D-Bus's own `ServiceUnknown`, `NameHasNoOwner`, `NoReply`, `Timeout`, `TimedOut`, `Disconnected`, `UnknownObject`; those pass through. A failed registration withdraws the exported objects again. Unregistering never throws.
- [ ] **Step 5: Run, expect PASS. Step 6: Commit** `feat(nearby): talk to BlueZ over D-Bus`

### Task 3: The plugin backend

**Files:**
- Create: `lib/core/services/nearby/ble/linux/bluez_peripheral_platform.dart`
- Modify: `lib/core/services/nearby/nearby_carrier.dart` (the exception only)
- Test: `test/core/services/nearby/ble/linux/bluez_peripheral_platform_test.dart`

**Interfaces:**
- Consumes: Tasks 1 and 2.
- Produces:
  - `class NearbyNotFindable implements Exception { const NearbyNotFindable(this.message); final String message; }` in `nearby_carrier.dart`: this device itself cannot be found, whatever is retried
  - `class BluezPeripheralPlatform extends UniversalBlePeripheralPlatform implements BluezGattHandler { BluezPeripheralPlatform({BluezDaemon? daemon}); }`

- [ ] **Step 1: Write the failing tests** against `FakeBluez`:

| Test | Asserts |
| --- | --- |
| nothing touches the bus until asked | `openBus` not called after construction and setting handlers |
| availability | `ready`, `bluetoothOff`, `unsupported` (no adapter, and no daemon); never `unknown` |
| hosting, then advertising | `fake.application` and `fake.advertisement` set, `Discoverable` true |
| advertising again changes nothing | one registration counted |
| `clearServices` with nothing hosted | completes |
| a read and a write reach the carrier's handlers | `deviceId` is `aa:bb:cc:dd:ee:ff`; `mtuChangedStream` gives 247 once for two requests at 247 |
| `getMaximumNotifyLength` | 244 after an MTU of 247; null for an unknown device and again after it disconnects |
| the doorbell | `updateCharacteristicValue` raises `fake.rings` by 1 |
| a disconnect is reported | `connectionStateStream` gives `(aa:..., false)`, also when the device object is removed |
| a new subscription reports connected devices as connected again | after a write and `startNotify`, one more `(aa:..., true)`, and no subscription event |
| power off and on | `startAdvertising` advertises again |
| daemon restarted; adapter unplugged and replugged | `startAdvertising` hosts and advertises again |
| cannot be found | `NearbyNotFindable` when the adapter lacks either manager, and when either registration is refused while powered |
| not this computer's fault | daemon missing, silent, or Bluetooth off: throws, but not `NearbyNotFindable` |

- [ ] **Step 2: Run, expect a compile failure. Step 3: Implement.** The backend keeps the wanted `PeripheralService`; `startAdvertising` registers it again when `BluezLost` cleared the registration. A silent call leaves nothing marked as registered.
- [ ] **Step 4: Run, expect PASS. Step 5: Commit** `feat(nearby): host the nearby service on Linux through BlueZ`

### Task 4: Whether other devices can find this one

**Files:**
- Modify: `nearby_carrier.dart`, `ble/ble_nearby_carrier.dart`, `multipeer/multipeer_nearby_carrier.dart`, `test/support/in_memory_nearby_carrier.dart`, `test/support/nearby_link_harness.dart`
- Test: `test/core/services/nearby/ble/ble_nearby_carrier_findable_test.dart`

**Interfaces:**
- Consumes: `NearbyNotFindable`.
- Produces: on `NearbyCarrier`, `bool get isFindable` and `Stream<bool> get findableChanges`. Multipeer and the fakes answer true and an empty stream. `BleNearbyCarrier.isFindable` is `canAdvertise` until a start throws `NearbyNotFindable`.

- [ ] **Step 1: Write the failing tests**, with a fake peripheral whose `startAdvertising` throws what the test sets:
  - `NearbyNotFindable`: `isFindable` false, `findableChanges` emits `false` once across two failed starts, and `startAdvertising` still throws
  - then a start that succeeds: `isFindable` true, emits `true`
  - `StateError`: `isFindable` stays true, nothing emitted
  - a start that succeeds first time emits nothing
- [ ] **Step 2: Run, expect a compile failure. Step 3: Implement. Step 4: Run, expect PASS**, with the existing `ble_nearby_carrier_hosting_test.dart`.
- [ ] **Step 5: Commit** `feat(nearby): report whether other devices can find this one`

### Task 5: Two links over one connection

**Files:**
- Create: `lib/core/services/nearby/ble/ble_link_ledger.dart`
- Modify: `lib/core/services/nearby/ble/ble_nearby_carrier.dart`
- Test: `test/core/services/nearby/ble/ble_link_ledger_test.dart`, `test/core/services/nearby/ble/ble_nearby_carrier_shared_test.dart`

**Interfaces:**
- Produces:
  - `class BleLinkLedger { void opened(String id); void closed(String id); bool hasLink(String id); bool get isEmpty; void holdDisconnect(String id); bool takeHeldDisconnect(String id); }`; `takeHeldDisconnect` is true once, and only when no link to `id` is open
  - `BleNearbyCarrier({..., this.sharedConnection = false})`

A dial in progress counts as an open link: the other device would otherwise see this one advertising during the seconds a dial takes and dial back.

- [ ] **Step 1: Write the failing ledger tests**: two links to one id need two closes; a held disconnect is taken once and only at the last close; ids are independent.
- [ ] **Step 2: Write the failing carrier tests** with a fake central and peripheral that record `disconnect`, `unsubscribe`, `startAdvertising` and `stopAdvertising`. With `sharedConnection: true`:

| Test | Asserts |
| --- | --- |
| closing a dialled link while the same device is linked in | no `disconnect`; one doorbell `unsubscribe`; the incoming endpoint still delivers |
| then the incoming link closes | exactly one `disconnect` |
| closing the only link | `disconnect` at once |
| a dial that fails while the same device is linked in | no `disconnect`; the incoming endpoint still delivers |
| a link to another device | does not hold the disconnect back |
| a second dial over a held connection | subscribes to the doorbell again |
| a dial starts | advertising is withdrawn before `connect` reaches the radio |
| an incoming link opens | advertising is withdrawn |
| the last link closes, or a dial fails | advertising returns |
| `startAdvertising` while linked | nothing reaches the radio until the last link closes |
| `stopAdvertising` while linked | advertising does not return at close |
| advertising that fails to return with `NearbyNotFindable` | `isFindable` false, no unhandled error |
| `sharedConnection: false` | closing the dialled link disconnects at once; no withdrawal; the `startAdvertising` count is unchanged |

- [ ] **Step 3: Run both, expect failures. Step 4: Implement.** The carrier keeps one "wanted" flag (set by `startAdvertising`, cleared by `stopAdvertising` and `dispose`) and one serial pass that makes the radio match `wanted && ledger.isEmpty`, checking again after each await. With `sharedConnection` false the pass is not used and today's calls stay as they are.
- [ ] **Step 5: Run, expect PASS**, with every test file in `test/core/services/nearby/ble/`, each named by path.
- [ ] **Step 6: Commit** `feat(nearby): keep a shared connection up while a link needs it`

### Task 6: Install it, and pair through it

**Files:**
- Create: `ble/linux/bluez_peripheral_install.dart`, `bluez_peripheral_install_io.dart`, `bluez_peripheral_install_web.dart`
- Modify: `lib/features/settings/presentation/providers/nearby_providers.dart`
- Test: `test/core/services/nearby/ble/linux/bluez_pairing_test.dart`

**Interfaces:**
- Consumes: Tasks 3 and 5.
- Produces: `bool installBluezPeripheral()`: true on Linux, installing once per process; false elsewhere. `nearbyCarrierProvider` passes the result as both `canAdvertise` (true, or null when false) and `sharedConnection`.

- [ ] **Step 1: Write the failing test.** A `BleNearbyCarrier(canAdvertise: true, sharedConnection: true)` over `BluezPeripheralPlatform` and `FakeBluez`. The other side is a `NearbyEndpoint` written in the test: `send` calls `fake.write` on the inbox in chunks of at most 244 bytes, and `inbound` polls `fake.read` on the outbox. It runs `NearbySession.openPairing()` against `accept(allowPairing: true)` on the endpoint from `carrier.incoming`. Assert that both sides show the same code and both pairings complete.
- [ ] **Step 2: Run.** Expect it to pass or to expose a real fault in Tasks 1 to 5; fix those there. **Step 3: Implement the install files and the provider.**
- [ ] **Step 4: Check the web build still compiles:** `flutter build web` ends without a `dart:io` or `dart:ffi` error.
- [ ] **Step 5: Commit** `feat(nearby): advertise on Linux`

### Task 7: The note in Settings

**Files:**
- Modify: `nearby_providers.dart` (`nearbyCanAdvertiseProvider` becomes `nearbyFindableProvider`), `lib/features/settings/presentation/widgets/sync/nearby_devices_section.dart`, the 11 files `lib/l10n/arb/app_*.arb` (key `settings_nearby_linuxNote` becomes `settings_nearby_notFindableNote`), then `flutter gen-l10n`
- Modify: `docs/design/specs/2026-10-26-nearby-bluetooth-sync-design.md` (one line pointing to the new design)
- Test: `nearby_devices_section_test.dart`, `cloud_sync_page_test.dart` (the override's name), `nearby_providers_test.dart`

**Interfaces:**
- Consumes: `isFindable`, `findableChanges`.
- Produces: `final nearbyFindableProvider = Provider<bool>`, current at once and rebuilt on each change.

- [ ] **Step 1: Before screenshot** of the section with the old note, phone and desktop width, taken before any change here.
- [ ] **Step 2: Write the failing tests.** Provider: true, then false after the carrier emits false, then true. Section: with `false`, one `textContaining("can't be found by other devices")`; with `true`, none; switching the provider false then true removes it.
- [ ] **Step 3: Run, expect failures. Step 4: Implement. Step 5: Run, expect PASS**, with `arb_parity_test.dart` and `untranslated_english_values_test.dart` by path.
- [ ] **Step 6: After screenshots:** a computer that can advertise, and one that cannot, at both widths.
- [ ] **Step 7: Commit** `feat(settings): say when this computer cannot be found nearby`
