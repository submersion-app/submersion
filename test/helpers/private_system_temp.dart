import 'dart:io';

import 'temp_dir.dart';

/// The temp directory of one test process, inside the one all share.
///
/// `flutter test` runs files in parallel processes, and each would otherwise
/// get the same `Directory.systemTemp`. App code that keeps files under fixed
/// names there then meets the files of another process: a sync resumed or
/// deleted the base export another test's device "a" was still uploading,
/// since the record of one names only the device and the provider
/// (issue #6146).
///
/// The harness installs one through `BlockedNetworkIOOverrides`, so tests
/// need no setup of their own. Files bundled into one isolate share it.
class PrivateSystemTemp {
  PrivateSystemTemp(this._shared);

  static const prefix = 'submersion_test_';

  final Directory Function() _shared;
  Directory? _own;

  /// Made when first asked for, and again if it has been deleted since.
  Directory get directory {
    final own = _own;
    if (own != null && own.existsSync()) return own;
    return _own = _shared().createTempSync(prefix);
  }

  /// Deletes the directory, if one was made. The shared one is never touched.
  Future<void> delete() async {
    final own = _own;
    _own = null;
    if (own != null) await deleteTempDir(own);
  }
}
