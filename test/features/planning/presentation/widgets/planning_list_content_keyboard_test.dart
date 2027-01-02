import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_list_content.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

void main() {
  testWidgets('beside the pane, arrows open pane tools and pass full pages '
      '(#3065)', (tester) async {
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final opened = <String?>[];
    final base = await getBaseOverrides();

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...base,
          divePlanSummariesProvider.overrideWith((ref) async => const []),
        ],
        child: PlanningListContent(
          showAppBar: false,
          onToolSelected: opened.add,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Weight Calculator'));
    await tester.pumpAndSettle();
    expect(opened, ['weight-calculator']);

    // The Trim Calculator takes the whole window, so Down only rests on it.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(opened, ['weight-calculator']);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(opened, ['weight-calculator', 'surface-interval']);

    // Back up: the Trim Calculator waits again, the Weight Calculator opens.
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
    }
    expect(opened, [
      'weight-calculator',
      'surface-interval',
      'weight-calculator',
    ]);

    // Up past the tools: Gas blender and Gas Calculators open a split view
    // of their own and the planner is a full page, so all three wait too.
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
    }
    expect(opened, [
      'weight-calculator',
      'surface-interval',
      'weight-calculator',
    ]);
  });
}
