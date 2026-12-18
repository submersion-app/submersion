import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_list_content.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../planner/series/series_fixtures.dart';

/// The hub's Dive Planner row starts a blank plan unless the one the editor
/// holds has unsaved changes (issue #5872).
void main() {
  late ProviderContainer c;

  Future<void> pumpHub(WidgetTester tester, {required bool unsaved}) async {
    final base = await getBaseOverrides();
    await tester.pumpWidget(
      testAppRouter(
        locale: const Locale('en'),
        overrides: [
          ...base,
          divePlanSummariesProvider.overrideWith((ref) async => const []),
        ],
        router: GoRouter(
          initialLocation: '/planning',
          routes: [
            GoRoute(
              path: '/planning',
              builder: (_, _) => const PlanningListContent(),
              routes: [
                GoRoute(
                  path: 'dive-planner',
                  builder: (_, _) => const Scaffold(body: Text('planner-stub')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    c = ProviderScope.containerOf(tester.element(find.text('Dive Planner')));
    c.read(planSeriesNotifierProvider);
    c
        .read(divePlanNotifierProvider.notifier)
        .loadPlan(
          seriesDiveState(
            id: 'held',
          ).copyWith(name: 'The held plan', isDirty: unsaved),
        );
    await tester.pump();
  }

  testWidgets('a saved plan gives way to a blank one', (tester) async {
    await pumpHub(tester, unsaved: false);

    await tester.tap(find.text('Dive Planner'));
    await tester.pumpAndSettle();

    expect(find.text('planner-stub'), findsOneWidget);
    expect(c.read(divePlanNotifierProvider).id, isNot('held'));
  });

  testWidgets('a plan with unsaved changes stays', (tester) async {
    await pumpHub(tester, unsaved: true);

    await tester.tap(find.text('Dive Planner'));
    await tester.pumpAndSettle();

    expect(find.text('planner-stub'), findsOneWidget);
    expect(c.read(divePlanNotifierProvider).id, 'held');
  });
}
