import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/platform/immersive_system_ui.dart';

import '../../helpers/system_ui_calls.dart';

void main() {
  testWidgets('entering hides both bars in sticky immersive mode', (
    tester,
  ) async {
    final calls = recordSystemUiCalls(tester);

    await enterImmersiveSystemUi();

    expect(calls, [
      'SystemChrome.setEnabledSystemUIMode SystemUiMode.immersiveSticky',
    ]);
  });

  testWidgets('leaving shows both bars before handing back edge to edge', (
    tester,
  ) async {
    final calls = recordSystemUiCalls(tester);

    await leaveImmersiveSystemUi();

    // edgeToEdge alone is skipped below Android 10 and would leave the bars
    // hidden there (#5987); manual mode with both overlays brings them back.
    expect(calls, restoreSystemUiCalls);
  });
}
