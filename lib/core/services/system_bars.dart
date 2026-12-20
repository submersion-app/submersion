import 'dart:async';

import 'package:flutter/services.dart';

/// Hands the system bars back after an immersive full-screen view.
///
/// `SystemUiMode.edgeToEdge` alone does nothing below Android 10 (API 29),
/// and `overlays` only counts in `SystemUiMode.manual`, so a view that went
/// `immersiveSticky` and restored with edgeToEdge left Android 8 and 9
/// without status and navigation bars for the rest of the app (#5987).
/// Showing both overlays first brings them back there; edgeToEdge then has
/// the last word wherever it is supported. Both calls go out at once, in
/// order, so this is safe from `dispose`.
void restoreSystemBars() {
  unawaited(
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: SystemUiOverlay.values,
    ),
  );
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
}
