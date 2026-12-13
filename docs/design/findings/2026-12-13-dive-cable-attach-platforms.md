# Plugging in a download cable opens the app (Findings)

Issue #5689. Some dive logs on Android offer to open themselves when the
diver plugs a USB download cable into the phone, and land on the download
screen. This note records what each platform Submersion ships on allows, and
what the first change does.

## Summary

| Platform | Opens the app when closed | Notices a cable while open | State |
| --- | --- | --- | --- |
| Android | Yes, `USB_DEVICE_ATTACHED` | Yes, same intent (`onNewIntent`) | Done |
| macOS | Only with a launch agent | Yes, IOKit matching | Possible later |
| Windows | No (AutoPlay does not cover serial ports) | Yes, `WM_DEVICECHANGE` | Possible later |
| Linux | Only with a udev rule and a user service | Yes, udev monitor | Possible later |
| iOS / iPadOS | No | No | Not possible |
| Web | No | No | Not possible |

## Android (done)

- The main activity lists `android.hardware.usb.action.USB_DEVICE_ATTACHED`
  with `res/xml/dive_cable_filter.xml`. When a listed cable is attached,
  Android asks "Open Submersion to handle ...?", with an "Always" box.
- Accepting grants the app USB permission for that device, so the download
  that follows asks for nothing more (`UsbSerialIoStream` sees
  `hasPermission` true).
- The filter is the set of cables the libdivecomputer plugin can open over
  USB serial, no more: the stock bridge chips of the vendored
  usb-serial-for-android drivers (FTDI, Silicon Labs CP210x, Prolific
  PL2303, WCH CH340/CH341) and the reprogrammed cables in
  `DiveCableIds.kt`. `test/platform/android_dive_cable_filter_test.dart`
  keeps the three in step.
- Left out on purpose: the CDC-ACM class match (any modem, phone or
  development board would offer the app), the GSM modem and Chrome debug
  drivers. The Mares Icon HD, the one CDC-ACM dive cable the plugin names,
  is listed by its IDs.
- `DiveCableAttachHandler` hands the cable to Dart: the launch intent once,
  on request (`takeLaunchCable`), and any later one from `onNewIntent`
  (`cableAttached`; the activity is `singleTask`). A launch from Recents
  replays the first intent with `FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY`, and is
  ignored.
- Dart waits until the app can show a page (a diver exists, setup is over,
  the navigator is built), as passport links and shared files do. Then:
  - exactly one saved computer has a USB connection this device has used:
    its page opens, where the diver starts the download. Nothing starts on
    its own;
  - otherwise (none, or several): Transfer > Dive Computers opens, where the
    diver picks one or adds one.
  - A download or import already running, or a dive computer page already
    open, keeps its screen: the cable is most likely the one in use,
    replugged.
- The cable cannot say which computer is on its other end (one FTDI cable
  serves many models), so the attach alone never picks between several
  computers.

## macOS (possible later)

- While the app runs: `IOServiceAddMatchingNotification` on
  `kIOFirstMatchNotification` for the same vendor and product IDs, or for
  `IOSerialBSDClient`, can offer the import screen. Low risk, a small native
  addition in the macOS runner.
- With the app closed: only launchd can react, through a LaunchAgent with
  `LaunchEvents` / `com.apple.iokit.matching`. That means installing and
  registering an agent (`SMAppService`), which is heavy for the gain and
  needs review against the sandbox and notarisation.

## Windows (possible later)

- AutoPlay and the "Choose what happens with this device" prompts cover
  storage, media and WPD devices, not COM ports, so there is no way to
  register an app for a serial cable.
- While the app runs: `RegisterDeviceNotification` with
  `GUID_DEVINTERFACE_COMPORT` (or `WM_DEVICECHANGE` with
  `DBT_DEVICEARRIVAL`) in the Windows runner can offer the import screen.
- With the app closed: only a resident helper (tray process, service, or a
  scheduled task triggered by a Kernel-PnP event) could start it. Not worth
  a background process.

## Linux (possible later)

- While the app runs: a udev monitor (netlink, `libudev` or polling
  `/dev/serial/by-id`) can offer the import screen.
- With the app closed: a udev rule can set `ENV{SYSTEMD_USER_WANTS}` to a
  systemd user unit that starts the app. It needs a rule in
  `/etc/udev/rules.d`, which Flatpak and Snap packages cannot install, so
  it would be an optional extra for distribution packages only.

## iOS and iPadOS (not possible)

- iOS gives apps no access to USB serial adapters at all: only MFi accessories
  through External Accessory, or DriverKit on M-series iPads with an
  entitlement Apple grants per driver. No dive cable qualifies, so there is
  nothing to download from and nothing that could launch the app.
- Dive computers reach iOS over Bluetooth only.

## Web (not possible)

- A page cannot be opened by a device. The web build offers no dive computer
  download in any case (`web_unavailable_routes.dart`).

## Follow-up

A desktop "cable plugged in while the app is open" prompt for macOS, Windows
and Linux is the next reasonable step; it is native work in three runners and
is left out of the first change to keep it small.
