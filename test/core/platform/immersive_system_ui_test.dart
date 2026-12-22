import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/platform/immersive_system_ui.dart';

import '../../helpers/system_ui_calls.dart';

void main() {
  testWidgets('entering hides both bars in sticky immersive mode', (
    tester,
  ) async {
    final calls = recordSystemUiCalls(tester);
    final page = Object();
    addTearDown(() => leaveImmersiveSystemUi(page));

    await enterImmersiveSystemUi(page);

    expect(calls, [
      'SystemChrome.setEnabledSystemUIMode SystemUiMode.immersiveSticky',
    ]);
  });

  testWidgets('leaving shows both bars before handing back edge to edge', (
    tester,
  ) async {
    final calls = recordSystemUiCalls(tester);
    final page = Object();
    await enterImmersiveSystemUi(page);
    calls.clear();

    await leaveImmersiveSystemUi(page);

    // edgeToEdge alone is skipped below Android 10 and would leave the bars
    // hidden there (#5987); manual mode with both overlays brings them back.
    expect(calls, restoreSystemUiCalls);
  });

  testWidgets('the bars stay hidden while another page still holds them', (
    tester,
  ) async {
    final calls = recordSystemUiCalls(tester);
    final closing = Object();
    final opening = Object();
    await enterImmersiveSystemUi(closing);
    // A second viewer opened while the first is still animating closed
    // enters before the first one's dispose leaves.
    await enterImmersiveSystemUi(opening);
    calls.clear();

    await leaveImmersiveSystemUi(closing);
    expect(calls, isEmpty);

    await leaveImmersiveSystemUi(opening);
    expect(calls, restoreSystemUiCalls);
  });

  testWidgets('leaving without having entered sends nothing', (tester) async {
    final calls = recordSystemUiCalls(tester);

    await leaveImmersiveSystemUi(Object());

    expect(calls, isEmpty);
  });
}
