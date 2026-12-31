import 'package:submersion/core/view_only/view_only_mode.dart';

/// The state every test under test/web/ starts from: the browser suite's
/// counterpart of `test/helpers/global_test_defaults.dart`, which reaches
/// dart:io and so cannot be compiled for a browser.
///
/// `test/web/flutter_test_config.dart` applies it once per entrypoint, and a
/// test that changes one of these calls it in its `tearDown`.
///
/// View only is off, so the database accepts writes (issue #4165).
void applyGlobalTestDefaults() {
  ViewOnlyMode.instance.debugActive = false;
}
