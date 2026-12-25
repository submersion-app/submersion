import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/icons/submersion_icons.dart';
import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_list_content.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

void main() {
  testWidgets('the planner and the saved plans carry their own glyphs', (
    tester,
  ) async {
    final base = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...base,
          divePlanSummariesProvider.overrideWith((ref) async => const []),
        ],
        child: const PlanningListContent(showAppBar: false),
      ),
    );
    await tester.pumpAndSettle();

    Finder iconBeside(String title, IconData icon) => find.descendant(
      of: find.widgetWithText(PlanningTile, title),
      matching: find.byIcon(icon),
    );
    expect(
      iconBeside('Dive Planner', SubmersionIcons.divePlanner),
      findsOneWidget,
    );
    expect(
      iconBeside('Saved plans', SubmersionIcons.divePlans),
      findsOneWidget,
    );
  });
}
