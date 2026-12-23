/// Keeps a dev build's data apart from the release app's.
/// See docs/developer/isolated-dev-data.md.
library;

export 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
export 'package:submersion/core/platform/data_isolation/data_isolation_install_io.dart'
    if (dart.library.js_interop) 'package:submersion/core/platform/data_isolation/data_isolation_install_web.dart';
