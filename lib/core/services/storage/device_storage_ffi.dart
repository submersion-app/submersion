/// Reads a volume's free and total bytes through FFI, on the platforms with
/// no method channel for it (Linux and Windows). The web build gets a stub,
/// so it never sees `dart:ffi`.
library;

export 'package:submersion/core/services/storage/device_storage_ffi_stub.dart'
    if (dart.library.ffi) 'package:submersion/core/services/storage/device_storage_ffi_io.dart';
