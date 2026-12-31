import 'package:submersion/features/pop_out/domain/pop_out_messages.dart';

/// A browser engine is never a pop-out window.
Future<PopOutLaunch?> readPopOutLaunch() async => null;

/// A browser has no pop-out window to show.
Future<void> showFailedPopOut() async {}

/// Never called in a browser: [readPopOutLaunch] finds no launch.
Future<void> runPopOutApp(PopOutLaunch launch) async {
  throw UnsupportedError('Browsers have no pop-out windows');
}
