# Nearby sync: advertise on Linux

Issue: #3732. Builds on
[nearby Bluetooth sync](2026-10-26-nearby-bluetooth-sync-design.md) (#3731).

## Intent

A Linux computer can only scan for nearby devices today, because
`universal_ble` has no way to host a Bluetooth service on Linux. Two Linux
computers therefore never meet. This change lets a Linux computer host the
Submersion nearby service itself, so it can be found like any other device.

## Goals

- Two Linux computers pair and sync over Bluetooth.
- A Linux computer is found by every other platform, not only the reverse.
- A Linux computer that cannot advertise says so in Settings, and only there.

## Non-goals

- Scanning on Linux: unchanged, still through `universal_ble`.
- The link, session and sync layers above the carrier: unchanged.
- Showing the note on other platforms when their advertising fails.
- Recovering the plugin's scanner after the Bluetooth daemon restarts.
- Background sync, and sandboxed Linux packages (we ship tar.gz, deb and rpm).

## Anti-goals

- Making Linux and phone pairs that sync today less reliable. The phone can now
  dial the Linux computer too; section 2 keeps that from cutting a sync short,
  except when both dial at the same moment.
- Touching Bluetooth at launch. As today, nothing opens the system bus until
  the link wants the radio.
- Any change in behaviour on Android, Apple platforms or Windows.

## Approaches

1. **Plug into the plugin (chosen by the maintainer).** `universal_ble`
   accepts a replacement for its advertising side through
   `UniversalBlePeripheral.setInstance`. We write one on top of BlueZ, the
   Linux Bluetooth daemon. The outbox, doorbell and ended-session handling in
   `BleNearbyCarrier` are reused as they are. The cost: it follows the
   plugin's interface, and one of its types (`PeripheralService`) is not
   exported, so the file imports it from the plugin's `src` folder, as
   `test/support/fake_ble_radio.dart` already does.
2. **A separate Linux carrier.** Independent of the plugin's interface, but it
   needs a second copy of the peripheral half of the carrier.

Ruled out: waiting for the plugin (3.5.1 still cannot advertise on Linux, and
`geolocator_linux` holds us at 3.1.0), and native C++ in `linux/runner` (the
same daemon interface, harder to test).

## Constraints

- **`dbus` only.** `dbus` (0.7.x, already resolved) becomes a direct
  dependency. The `bluez` package is not used for this: it has no GATT server,
  and its advertisement object cannot set `Discoverable`.
- **The web build compiles the carrier.** `dbus` needs `dart:io`, so the
  backend sits behind a conditional import, with a stub for the web.
- **No Bluetooth in CI, and none on the development machine.** Everything here
  is tested against a fake daemon. Real radios are a manual checklist.

## How BlueZ hosts a service

The app exports objects on the D-Bus system bus and the daemon calls into
them. `GattManager1.RegisterApplication` is given a root object; the daemon
reads the tree under it with one `GetManagedObjects` call.
`LEAdvertisingManager1.RegisterAdvertisement` is given an advertisement
object. When the app exits, the daemon drops both by itself.

Facts the design depends on, checked against BlueZ's source and docs:

| Fact | Consequence |
| --- | --- |
| A scanning BlueZ ignores a new device whose advertisement lacks the discoverable flag, by default | The advertisement sets `Discoverable` to true, or two Linux computers would still not meet |
| Reads and writes name the device (`device`) and its MTU (`mtu`) in their options | One outbox per device works, and the MTU needs no other source |
| `StartNotify` and `StopNotify` name no device | A link opens on the first write, never on a subscription, and a hello marks a new session |
| A `Value` change goes to every subscriber | The doorbell may ring for a device with nothing waiting; it reads an empty outbox and stops |
| `Device1.Disconnect` ends the whole connection, both directions | The shared-connection rule below |
| An advertisement lacks "BR/EDR not supported" while the computer is itself visible to classic Bluetooth, and a BlueZ that saw it so dials over classic Bluetooth | The known limit below |
| A device that was only sighted is forgotten about 30 seconds later | Being forgotten counts as leaving only for a device that was connected |
| The adapter plugged in last is listed first | The adapter in use is kept, not taken afresh from the list |
| The bus starts a stopped daemon for any call not marked otherwise | Our calls are marked, or stopping Bluetooth would be undone |

**Known limit: two visible Linux computers.** A computer can be made visible
to classic Bluetooth, and some desktops do so while their Bluetooth settings
are open. BlueZ then dials it over classic Bluetooth, where the dialling side
does not reach the nearby service. One visible computer can still dial the
other; with both visible, neither dial works. BlueZ offers an app the choice
of LE only through interfaces it marks experimental, and turning the
computer's visibility off is not this app's to do. So this stays as it is, and
is on the manual checklist.

## Design

### 1. The Linux backend

`BluezPeripheralPlatform` extends the plugin's
`UniversalBlePeripheralPlatform`. It lives in
`lib/core/services/nearby/ble/linux/`, in small files: the backend, the
exported GATT objects, the advertisement object, and the calls to the daemon.

It is installed once per process, on Linux only, before the first
`BleNearbyCarrier` is built; a later carrier (after a provider restart) reuses
it. It opens its bus connection on first use. `BleNearbyCarrier.canAdvertise`
is then true on Linux.

- **Adapter.** The first adapter the daemon lists, which is the one the
  plugin scans with, and from then on that one for as long as it is listed.
  Another adapter plugged in later changes nothing.
- **`getAvailabilityState`.** `ready` when that adapter is powered,
  `bluetoothOff` when it is not, `unsupported` when there is none. Never
  `unknown`, which the carrier would wait out.
- **`addService`, `clearServices`.** Export or withdraw the object tree and
  register or unregister it. `clearServices` with nothing registered succeeds.
- **`startAdvertising`.** Registers the advertisement: type `peripheral`, the
  service UUID, `Discoverable` true, no name. The link asks for this on every
  refresh, so it does nothing when already advertising. If the daemon has lost
  the service since, it registers that again first.
- **Reads and writes** go to the handlers the carrier sets. The device comes
  from the `device` option as a lower-case address, the form the plugin's
  scanner reports, so both directions of a pair share one id. A changed MTU is
  reported before the handler runs. A write at an offset above 0 is refused:
  the carrier never sends one.
- **`updateCharacteristicValue`** signals a `Value` change on the doorbell.
- **`getMaximumNotifyLength`** is the device's MTU less 3, or null when unknown.
- **Connections.** The backend follows `Connected` on the daemon's device
  objects and reports each change. A device object that disappears counts as
  disconnected if the device was connected.
- **A new session over a connection that stayed up.** The carrier ignores
  writes from a device whose session it ended, so that late ones open nothing.
  Elsewhere a subscription ends that, but `StartNotify` does not say who
  subscribed, and guessing is wrong as soon as a mouse or a headset is
  connected too. So with a shared connection the carrier goes by the hello:
  the first write of every session begins with one, in plaintext, and a write
  names its device. A hello clears that device's mark. It also replaces a link
  still open to that device, whose old session would refuse it. Such a link is
  left over when the device unsubscribed, or left while its classic Bluetooth
  connection (sound, say) stayed up: the daemon reports neither. The backend
  accepts `StartNotify` and `StopNotify` and passes nothing on.
- **Losing the daemon or the adapter.** When Bluetooth is switched off, the
  advertisement is forgotten; when the daemon goes away, everything is. The
  next `startAdvertising` starts again.
- **Getting them back.** The backend, not the plugin, tells the carrier on Linux
  whether Bluetooth is on. The plugin watches the adapter it found first, so
  after a daemon restart or a replaced adapter it reports nothing more. The
  backend reports the daemon or an adapter returning as a change, and the link's
  usual refresh then hosts and advertises again. A call that fails is not
  reported as a change, or that refresh would run for ever.
- **A daemon that was stopped** stays stopped. Only the first ask since the app
  started may start it. After that, neither the backend's own calls nor the
  plugin's request to end a scan reach a daemon that is not running.
- **A scanner that did not start.** The plugin starts its scanner once and, after
  a failure, never answers again. `BluezScanner` makes that start in a guarded
  zone of its own and keeps the outcome. A computer whose scanner failed can
  still be found by other devices, and scans again after the app restarts.

### 2. One connection, two links

When two Linux computers sight each other, both dial, and both links run over
one Bluetooth connection. The link manager keeps the link that the lower device
id started and closes the other. Closing a link this device dialled calls
`disconnect`, which on Linux would end the kept link too.

On Linux only, `BleNearbyCarrier` follows three rules, where a link is an open
endpoint in either direction:

1. Closing a dialled link, or failing to open one, disconnects only when no
   other link to that device is open. When it holds the disconnect back, it
   unsubscribes from the doorbell instead, so a phone counts a later dial over
   the same connection as a new session (a Linux computer goes by the hello). A
   link whose connection was lost disconnects nothing when it is closed: the
   device may be back over a new connection by then.
2. After holding a disconnect back, the carrier disconnects once the last link
   to that device closes. A dial to that device waits for a disconnect still
   under way, for up to five seconds: BlueZ takes about two, and reports the
   ending connection as connected until then. A dial that waited in vain fails,
   and a later sighting tries again: the old disconnect could still end it.
3. While any link is open, the advertisement is withdrawn. It returns when the
   last link closes, if the manager still wants it, and is asked for again when
   a device disconnects: some adapters cannot advertise while one is connected,
   and it often still is when its link closes. The hosted service stays
   registered throughout, and withdrawing is not a failure for section 3.

Rule 3 is for phones, which do not follow rules 1 and 2. A device learns who is
behind a Bluetooth address only by dialling it, so a phone that Linux dialled
would dial Linux back in the middle of the sync, find the link redundant and
close it, which on Apple devices can drop the shared connection (issue #4154).
A phone that cannot see Linux advertising does not dial it.

The cost of rule 3: while a Linux computer is linked to one device, a third
device cannot find it. The Linux computer still scans, so it can find the third
device. What remains is both devices dialling at the same moment. If the phone
then drops the connection, the sync resumes at a later sighting, as after any
lost link.

### 3. The note in Settings

`canAdvertise` keeps its meaning (can this platform host the service at all)
and still decides whether the manager tries. `NearbyCarrier` gains the current
answer to "can other devices find this one", as a value and a stream of
changes. It is true until a start fails for a reason that belongs to this
computer, and true again when a start succeeds. Each refresh tries again, and so
does each device that disconnects.

| Outcome of a start | Note |
| --- | --- |
| The adapter has no GATT server or no LE advertising | Shown |
| The daemon, while Bluetooth is on, refuses the service or the advertisement | Shown |
| Bluetooth is off, or the daemon is missing or does not answer | Not shown: the paired-device rows already cover Bluetooth being off |
| Started | Not shown, and removed if it was |

Every failure is also logged with the daemon's error name.

`nearbyCanAdvertiseProvider` becomes a provider of this live answer. The
switch's subtitle then reads:

```
Sync nearby automatically                                   [ on ]
When a paired device is open nearby, over Bluetooth
This computer's Bluetooth can't be found by other devices, so it
syncs with any nearby device except another computer like it
```

On a Linux computer that can advertise, only the first subtitle line shows.
The text replaces `settings_nearby_linuxNote` in every app language. It
appears after the first attempt, so a diver who has never used nearby sync
sees no note.

## Testing

- **Backend,** against a fake daemon on a private in-process bus (`dbus`
  ships a server): the exported tree, the advertisement's properties, reads
  and writes with device, MTU and offset, connection changes, repeated starts,
  power off and on, daemon restart, and each row of the table above.
- **One full pairing** through the backend: a test central that only reads and
  writes characteristics completes a real `NearbySession` handshake.
- **Carrier:** the three shared-connection rules, a second dial over a held
  connection, and that no other platform follows these rules.
- **Settings:** the note appears, disappears, and stays away.

The bus tests must run on Linux CI, not skip there.

## Manual checklist (real devices)

1. Two Linux computers: pair, sync, add a dive on each, sync again without
   restarting either app.
2. The same pair, both opened at the same moment, several times: one session
   runs to the end each time.
3. Linux with an iPhone and with an Android phone, dialled from each side.
   Watch for an unexpected system pairing prompt on the phone: BlueZ looks at
   the services of any device that connects to it.
4. Linux with an iPhone and with an Android phone, automatic sync on, during a
   first full copy that Linux started: the copy finishes in one session.
5. A buddy card swap between a Linux computer and a phone, asked from each side.
6. Bluetooth off and on again on the Linux computer while the app is open.
7. The app restarted on one Linux computer, then another sync: BlueZ remembers
   a device's services between connections.
8. A Linux computer whose adapter cannot advertise: the note appears.
9. Two Linux computers with the system's Bluetooth settings open on both, then
   on one, then on neither: which of these pair (see the known limit).
10. A Bluetooth mouse connected to the Linux computer, and a phone that dials it
    twice in a row: the second session opens as well.

## Left to the builder

- Names and splits within `lib/core/services/nearby/ble/linux/`, D-Bus object
  paths, and the names of the carrier's new members.
- The translations of the note.
- The comment on `universal_ble` in `pubspec.yaml`, which says Linux cannot
  advertise, and a pointer from the first design to this one.
