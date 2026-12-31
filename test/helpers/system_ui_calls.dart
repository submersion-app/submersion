import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records every system UI mode and overlay request sent to the platform, as
/// `<method> <arguments>` lines, for the rest of the test.
///
/// The mock handler comes off again when the test ends, so the next test file
/// in the same isolate sees the platform channel as it was.
List<String> recordSystemUiCalls(WidgetTester tester) {
  final calls = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method.startsWith('SystemChrome.setEnabledSystemUI')) {
      calls.add('${call.method} ${call.arguments}');
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return calls;
}

/// What leaving an immersive page must send: both bars shown in manual mode,
/// which Android 8 and 9 honour, then edge to edge for Android 10 and up.
const restoreSystemUiCalls = [
  'SystemChrome.setEnabledSystemUIOverlays '
      '[SystemUiOverlay.top, SystemUiOverlay.bottom]',
  'SystemChrome.setEnabledSystemUIMode SystemUiMode.edgeToEdge',
];
