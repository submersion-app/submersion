import 'package:flutter/services.dart';

/// Hides the status and navigation bars until the user swipes from an edge,
/// for pages that give their content the whole display.
///
/// A no-op on desktop platforms and the web.
Future<void> enterImmersiveSystemUi() =>
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

/// Brings the status and navigation bars back after [enterImmersiveSystemUi].
///
/// Flutter's Android engine skips [SystemUiMode.edgeToEdge] below Android 10
/// (API 29), and the `overlays` argument is only read in
/// [SystemUiMode.manual], so asking for edge to edge alone leaves Android 8
/// and 9 in sticky immersive mode for the rest of the app (#5987). Showing
/// both overlays in manual mode first brings the bars back everywhere, and
/// edge to edge then has the last word wherever it is supported.
///
/// Both requests go out at once, in order, so a caller in `dispose` that
/// cannot await still sends the pair together.
Future<void> leaveImmersiveSystemUi() => Future.wait([
  SystemChrome.setEnabledSystemUIMode(
    SystemUiMode.manual,
    overlays: SystemUiOverlay.values,
  ),
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
]);
