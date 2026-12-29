/// Gives universal_ble an advertising half on Linux, where the plugin has
/// none (issue #3732). BlueZ is reached over D-Bus, which needs `dart:io`,
/// so the browser build gets a stub.
library;

export 'package:submersion/core/services/nearby/ble/linux/bluez_peripheral_install_io.dart'
    if (dart.library.js_interop) 'package:submersion/core/services/nearby/ble/linux/bluez_peripheral_install_web.dart';
