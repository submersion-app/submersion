import 'package:flutter/services.dart';

/// The pages currently holding the system bars hidden, by identity.
///
/// A page is disposed only once its pop animation ends, so the next
/// full-screen page can enter before the last one leaves; a viewer left on
/// the stack beneath another route also still holds them.
final Set<Object> _holders = Set.identity();

/// Hides the status and navigation bars until the user swipes from an edge,
/// for a page that gives its content the whole display.
///
/// [holder] is the page asking, usually its `State`; pass the same object to
/// [leaveImmersiveSystemUi] when the page goes. Phones and tablets only:
/// desktop and web engines do not handle the request.
Future<void> enterImmersiveSystemUi(Object holder) {
  _holders.add(holder);
  return SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
}

/// Releases [holder]'s hold on the system bars, and brings them back once no
/// other page holds them.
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
Future<void> leaveImmersiveSystemUi(Object holder) {
  if (!_holders.remove(holder) || _holders.isNotEmpty) return Future.value();
  return Future.wait([
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: SystemUiOverlay.values,
    ),
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
  ]);
}
