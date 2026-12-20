import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/system_bars.dart';

import '../../helpers/system_ui_calls.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          calls.add(call);
          return null;
        });
  });

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );

  test('shows both bars before handing back edge to edge', () async {
    // edgeToEdge alone does nothing below Android 10 (API 29), which would
    // leave Android 8 and 9 in sticky immersive mode (#5987).
    restoreSystemBars();
    await pumpEventQueue();

    expect(systemUiCalls(calls), restoreSystemBarsCalls);
  });
}
